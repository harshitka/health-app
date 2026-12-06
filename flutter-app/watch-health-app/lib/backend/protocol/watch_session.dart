import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:watch_health/backend/protocol/app_messages.dart';
import 'package:watch_health/backend/protocol/byte_link.dart';
import 'package:watch_health/backend/protocol/tsdb.dart';
import 'package:watch_health/backend/protocol/d2d.dart';
import 'package:watch_health/backend/protocol/mcf_frame.dart';
import 'package:watch_health/backend/protocol/urpc.dart';

/// Device ids on the link: this app is 0, the watch ("daemon") is 1.
const int phoneId = 0;
const int watchId = 1;

/// `UDBD_SERVER_VER_NUM` sent in `_link_up2`.
const int udbdVersion = 0x10400;

typedef SessionLog = void Function(String line);

class RpcTimeout implements Exception {
  RpcTimeout(this.what);
  final String what;
  @override
  String toString() => 'Timeout waiting for $what';
}

class TsdbError implements Exception {
  TsdbError(this.table, this.result);
  final String table;
  final int result;
  @override
  String toString() => 'tsdb $table: result $result (table not found?)';
}

/// Request/response session over MCF + D2D + uRPC. Read-only helpers only.
class WatchSession {
  WatchSession(
    this._link, {
    SessionLog? log,
    this.chunkSize = 512,
    int Function()? nowMs,
  }) : _log = log ?? ((_) {}),
       _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _sub = _link.incoming.listen(_onBytes);
  }

  final int Function() _nowMs;
  final AppMessageReceiver _appReceiver = AppMessageReceiver();
  final StreamController<WatchMessage> _messages =
      StreamController<WatchMessage>.broadcast();

  /// App-level messages the watch sends (`msg_send_ubjson`), e.g. live heart
  /// rate as intent 30501.
  Stream<WatchMessage> get messages => _messages.stream;

  final ByteLink _link;
  final SessionLog _log;
  final int chunkSize;
  final McfFrameDecoder _decoder = McfFrameDecoder();
  final Map<int, Completer<D2dPacket>> _pending = {};
  late final StreamSubscription<List<int>> _sub;
  int _frameId = 0;
  int _pktId = 0;
  int _rxChunks = 0;

  /// Called for requests initiated by the watch. Return the response payload,
  /// or null to answer "service not found" like the stock app does.
  Uint8List? Function(String service, int version, Uint8List input)?
  onWatchRequest;

  Future<void> dispose() async {
    await _sub.cancel();
    await _messages.close();
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('session closed'));
    }
    _pending.clear();
  }

  // ---- receive path -------------------------------------------------------

  void _onBytes(List<int> chunk) {
    _rxChunks++;
    _log('RX#$_rxChunks ${_hex(chunk)}');
    for (final payload in _decoder.add(chunk)) {
      final pkt = D2dPacket.decode(payload);
      if (pkt == null) {
        _log('RX non-D2D payload: ${_hex(payload)}');
        continue;
      }
      if (pkt.dst != phoneId) continue; // not for us
      _log(
        'RX ${pkt.type.name} id=${pkt.id} src=${pkt.src} '
        'ack=${pkt.needAck} rsp=${pkt.needRsp} len=${pkt.payload.length}',
      );
      switch (pkt.type) {
        case D2dType.rsp:
          if (pkt.needAck) _sendAck(pkt);
          _pending.remove(pkt.id)?.complete(pkt);
        case D2dType.ack:
          _pending.remove(pkt.id)?.complete(pkt);
        case D2dType.req:
          _handleWatchRequest(pkt);
        case D2dType.broadcast:
        case D2dType.proxy:
          break;
      }
    }
  }

  void _handleWatchRequest(D2dPacket req) {
    if (req.needAck) _sendAck(req);
    final p = req.payload;
    final zero = p.indexOf(0);
    Uint8List out = Uint8List.fromList(utf8.encode('service not found'));
    if (zero > 0 && zero + 1 < p.length) {
      final service = utf8.decode(p.sublist(0, zero), allowMalformed: true);
      final version = p[zero + 1];
      final input = Uint8List.fromList(p.sublist(zero + 2));
      if (service == 'msg_send_ubjson') {
        final (code, msg) = _appReceiver.handle(input);
        out = Uint8List.fromList([code]);
        if (msg != null) {
          _log('MSG ${msg.from} intent=${msg.intent} data=${msg.data}');
          _messages.add(msg);
        }
      } else if (onWatchRequest != null) {
        final r = onWatchRequest!(service, version, input);
        if (r != null) out = r;
      }
    }
    if (!req.needRsp) return;
    _send(
      D2dPacket(
        src: phoneId,
        dst: req.src,
        id: req.id,
        type: D2dType.rsp,
        payload: out,
      ),
    );
  }

  void _sendAck(D2dPacket of) =>
      _send(D2dPacket(src: phoneId, dst: of.src, id: of.id, type: D2dType.ack));

  // ---- send path ----------------------------------------------------------

  Future<void> _send(D2dPacket pkt) async {
    _frameId = (_frameId + 1) & 0xFF;
    final frame = encodeMcfFrame(pkt.encode(), _frameId);
    _log('TX ${pkt.type.name} id=${pkt.id} dst=${pkt.dst} ${_hex(frame)}');
    for (var i = 0; i < frame.length; i += chunkSize) {
      final end = (i + chunkSize < frame.length) ? i + chunkSize : frame.length;
      await _link.write(frame.sublist(i, end));
    }
  }

  /// Sends a uRPC request and returns the raw response payload (null when
  /// [needRsp] is false). Retries re-send the same packet id.
  Future<Uint8List?> exec(
    String service,
    List<int> input, {
    int version = 1,
    bool needRsp = true,
    Duration timeout = const Duration(seconds: 3),
    int retries = 1,
  }) async {
    final id = _pktId;
    _pktId = (_pktId + 1) & 0xFF;
    final pkt = D2dPacket(
      src: phoneId,
      dst: watchId,
      id: id,
      type: D2dType.req,
      needRsp: needRsp,
      payload: buildUrpcRequest(service, version, input),
    );
    if (!needRsp) {
      await _send(pkt);
      return null;
    }
    for (var attempt = 0; attempt <= retries; attempt++) {
      final c = Completer<D2dPacket>();
      _pending[id] = c;
      await _send(pkt);
      try {
        final r = await c.future.timeout(timeout);
        return r.payload;
      } on TimeoutException {
        _pending.remove(id);
        _log('timeout: $service (attempt ${attempt + 1})');
      }
    }
    throw RpcTimeout(service);
  }

  /// Calls an FFI function on the watch. The first returned argument is the
  /// function's return value.
  Future<List<UrpcArg>> ffi(
    String func, {
    List<UrpcArg> args = const [],
    Duration timeout = const Duration(seconds: 3),
    int retries = 1,
  }) async {
    // Safety: the watch firmware reboots if `_dev_info` is called without its
    // key and output buffer. Refuse malformed calls instead of sending them.
    if (func == '_dev_info' && (args.length != 2 || !args[1].isEditable)) {
      throw ArgumentError('_dev_info needs (key, outBuffer); use devInfo()');
    }
    final out = await exec(
      'ffi',
      buildFfiInput(func, args),
      timeout: timeout,
      retries: retries,
    );
    return UrpcArg.parseAll(out ?? const []);
  }

  // ---- handshake and health check ----------------------------------------

  /// Mirrors the stock app: `_link_up`, then `_link_up2` with the version.
  Future<void> linkUp() async {
    await ffi('_link_up', timeout: const Duration(seconds: 2));
    final json = '{"version": $udbdVersion}';
    await exec(
      '_link_up2',
      utf8.encode(json),
      timeout: const Duration(seconds: 3),
      retries: 0,
    );
  }

  /// Reads one `_dev_info` key, exactly as the stock app does: the key as a
  /// NUL-terminated string plus a 32-byte output buffer. Calling `_dev_info`
  /// without these arguments rebooted the watch.
  Future<String> devInfo(String key) async {
    final out = await ffi(
      '_dev_info',
      args: [UrpcArg.string('$key\u0000'), UrpcArg.outBuffer(32)],
      timeout: const Duration(seconds: 2),
    );
    if (out.length < 2) return '';
    final n = out[0].value as int;
    final buf = out[1].value as List<int>;
    return String.fromCharCodes(buf.take(n.clamp(0, buf.length)));
  }

  /// MTU, firmware version and zlib support, the three keys the stock app reads.
  Future<Map<String, String>> deviceInfo() async => {
    for (final k in const ['udbd.mtu', 'udbd.ver', 'udbd.zlib.decompress'])
      k: await devInfo(k),
  };

  /// Sends an app message to watch app [app] through `msg_recv_ubjson`, as the
  /// stock app does for firmware newer than 2.4.2. Returns true when the watch
  /// answers APP_SEND_MSG_SUCCESS.
  Future<bool> sendAppMessage(String app, String json) async {
    final out = await exec(
      'msg_recv_ubjson',
      buildAppMessage(app, json, _nowMs()),
      timeout: const Duration(seconds: 3),
      retries: 0,
    );
    final r = out ?? Uint8List(0);
    _log('msg_recv_ubjson reply: ${_hex(r)}');
    // The stock app checks byte 1 of the reply.
    final code = r.length > 1 ? r[1] : (r.isNotEmpty ? r[0] : -1);
    return code == appSendMsgSuccess;
  }

  int _taskId = 0;

  /// Sends `{"intent", "data", "taskId"}` to watch app [app] and waits for the
  /// watch's message carrying the same taskId (`sendMsgWithResult`).
  Future<WatchMessage?> requestAppMessage(
    String app,
    int intent,
    Map<String, Object?> data, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    _taskId = (_taskId % 30000) + 1;
    final id = _taskId;
    final reply = messages
        .firstWhere((m) => m.taskId == id)
        .timeout(timeout)
        .then<WatchMessage?>((m) => m, onError: (_) => null);
    final json = jsonEncode({'intent': intent, 'data': data, 'taskId': id});
    await sendAppMessage(app, json);
    return reply;
  }

  /// Reads records from a watch time-series table, paging like the stock
  /// `service_tsdb_query`. Times are unix seconds.
  Future<List<TsdbRecord>> tsdbQuery(
    String table, {
    required int fromSec,
    required int toSec,
    int maxPages = 50,
    String? eventId,
  }) async {
    final out = <TsdbRecord>[];
    var index = 0;
    var count = -1;
    eventId ??= _uuid4();
    for (var page = 0; page < maxPages; page++) {
      final raw = await exec(
        'tsdb_query',
        buildTsdbQuery(
          table: table,
          fromSec: fromSec,
          toSec: toSec,
          index: index,
          count: count,
          eventId: eventId,
        ),
        timeout: const Duration(seconds: 3),
        retries: 2,
      );
      final p = TsdbPage.parse(raw ?? const []);
      out.addAll(p.records);
      if (p.bufIsFull) {
        index += p.count;
        if (count != -1 && count > p.count) count -= p.count;
        continue;
      }
      if (p.result != 0 && out.isEmpty) {
        throw TsdbError(table, p.result);
      }
      break;
    }
    return out;
  }

  static final Random _rng = Random.secure();
  static String _uuid4() {
    final b = List<int>.generate(16, (_) => _rng.nextInt(256));
    b[6] = (b[6] & 0x0F) | 0x40;
    b[8] = (b[8] & 0x3F) | 0x80;
    final h = _hex(b).replaceAll(' ', '');
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// Asks the watch for its battery level, like the stock `getBattery`
  /// (intent 20300 to `launcher`, answered with the same taskId).
  Future<BatteryInfo?> getBattery() async {
    final m = await requestAppMessage(
      appLauncher,
      intentBattery,
      {},
      timeout: const Duration(seconds: 8),
    );
    final pct = m?.batteryPercent;
    return pct == null ? null : BatteryInfo(pct, m!.chargeState);
  }

  /// Starts or stops live heart rate. While enabled the watch sends
  /// `REQUEST_HEART` (30501) messages on [messages].
  Future<bool> setRealtimeHeart(bool enable) =>
      sendAppMessage(appHeartRate, realtimeHeartJson(enable: enable));

  Future<List<UrpcArg>> ping() => ffi(
    '_ping',
    args: [UrpcArg.u8(0xFF)],
    timeout: const Duration(seconds: 2),
    retries: 0,
  );

  static String _hex(List<int> b) =>
      b.map((e) => e.toRadixString(16).padLeft(2, '0')).join(' ');
}
