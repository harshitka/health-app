import 'dart:convert';
import 'dart:typed_data';

import 'package:watch_health/backend/protocol/ubjson.dart';

/// Watch app ids (`MsgAppIdEnum` in the stock app).
const String appLauncher = 'launcher';
const String appHeartRate = 'com.realthread.Heartrate';
const String appActiveRecord = 'com.realthread.ActiveRecord';

/// Message intents (`MsgIntentEnum` in the stock app).
const int intentRealtimeHeart = 30500; // phone -> watch: enable/disable
const int intentRequestHeart = 30501; // watch -> phone: {"heart": bpm}
const int intentRequestHeartRri = 30502;
const int intentPressureReport = 30204; // watch -> phone: {"score", "grade"}
const int intentBattery = 20300; // watch -> phone: {"battery", "chargeState"}
const int intentActivateDataRequest = 30300; // phone -> watch: sync health

/// Result codes the phone returns for `msg_send_ubjson`
/// (`APP_SEND_MSG_FAILED` / `APP_SEND_MSG_SUCCESS` in the stock app).
const int appSendMsgFailed = 204;
const int appSendMsgSuccess = 205;

/// One app-level message from the watch: `{"intent", "data", "taskId"}`.
class WatchMessage {
  WatchMessage({
    required this.from,
    required this.to,
    required this.intent,
    required this.data,
    required this.taskId,
    required this.raw,
  });

  final String from;
  final String to;
  final int intent;
  final Map<String, Object?> data;
  final int taskId;
  final String raw;

  /// Heart rate in bpm for a `REQUEST_HEART` message, else null.
  int? get heartRate {
    if (intent != intentRequestHeart) return null;
    final h = data['heart'];
    return h is num ? h.toInt() : int.tryParse('$h');
  }

  /// Stress score (0 means no valid measurement) for a pressure report.
  int? get stressScore =>
      intent == intentPressureReport ? _int(data['score']) : null;

  /// Battery percent for a battery report.
  int? get batteryPercent =>
      intent == intentBattery ? _int(data['battery']) : null;

  /// Raw `chargeState` of a battery report (0, 1 or 2; see [BatteryInfo]).
  int? get chargeState =>
      intent == intentBattery ? _int(data['chargeState']) : null;

  static int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v');

  /// The watch's own time for the reading (`data.timestamp`, unix seconds).
  DateTime? get watchTime {
    final t = data['timestamp'];
    if (t is! num || t <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      (t * 1000).round(),
      isUtc: true,
    ).toLocal();
  }

  /// Parses the inner JSON the watch sends. `data` may be a JSON object, a
  /// string holding JSON, or an empty string.
  static WatchMessage parse(String from, String to, String json) {
    final m = jsonDecode(json) as Map<String, Object?>;
    Map<String, Object?> data = const {};
    final d = m['data'];
    if (d is Map<String, Object?>) {
      data = d;
    } else if (d is String && d.isNotEmpty) {
      final parsed = jsonDecode(d);
      if (parsed is Map<String, Object?>) data = parsed;
    }
    return WatchMessage(
      from: from,
      to: to,
      intent: (m['intent'] as num?)?.toInt() ?? 0,
      data: data,
      taskId: (m['taskId'] as num?)?.toInt() ?? 0,
      raw: json,
    );
  }

  @override
  String toString() => 'WatchMessage($from -> $to intent=$intent data=$data)';
}

/// Watch battery level.
///
/// `chargeState` meaning is inferred: the stock app maps 0/1/2 to three
/// distinct WearEngine states, and 1 is "charging" in both schemes. 0 is
/// taken as not charging and 2 as full.
class BatteryInfo {
  BatteryInfo(this.percent, this.chargeState);
  final int percent;
  final int? chargeState;

  bool get charging => chargeState == 1;
  bool get full => chargeState == 2;

  String get stateLabel => switch (chargeState) {
    0 => 'not charging',
    1 => 'charging',
    2 => 'full',
    null => '',
    _ => 'state $chargeState',
  };
}

/// Reassembles `msg_send_ubjson` requests from the watch, mirroring
/// `AppServer.msg_send_ubjson` in the stock app, including its reply codes.
class AppMessageReceiver {
  Object? _timestamp;
  final BytesBuilder _buf = BytesBuilder();
  int _index = 0;

  /// Returns the one-byte reply and the message, once a message is complete.
  (int, WatchMessage?) handle(Uint8List input) {
    final Map<String, Object?> obj;
    try {
      obj = ubjsonDecode(input) as Map<String, Object?>;
    } catch (_) {
      return (appSendMsgFailed, null);
    }
    final body = obj['body'] as Map<String, Object?>? ?? const {};
    final c = body['content'] as Map<String, Object?>? ?? const {};
    final total = (c['total'] as num?)?.toInt() ?? 0;
    final index = (c['index'] as num?)?.toInt() ?? 0;
    final chunk = c['msg'];

    if (_timestamp != c['timestamp']) {
      _timestamp = c['timestamp'];
      _buf.clear();
      _index = 0;
    }
    if (_buf.length < total) {
      if (chunk is Uint8List) _buf.add(chunk);
      if (chunk is String) _buf.add(utf8.encode(chunk));
      _index = index;
    }
    if (_index == total) {
      final bytes = _buf.takeBytes();
      if (body['tag'] != 'message') return (appSendMsgFailed, null);
      try {
        final inner = ubjsonDecode(bytes);
        final json = inner is String ? inner : utf8.decode(bytes);
        final msg = WatchMessage.parse(
          '${obj['from'] ?? ''}',
          '${obj['to'] ?? ''}',
          json,
        );
        return (appSendMsgSuccess, msg);
      } catch (_) {
        return (appSendMsgFailed, null);
      }
    }
    if (_index > total) _buf.clear();
    // The stock app also answers "failed" for intermediate chunks.
    return (appSendMsgFailed, null);
  }
}

/// Builds the `msg_recv_ubjson` input that sends [json] to the watch app
/// [app], exactly as `service_app_msg_recv_ubjson` does for one chunk.
Uint8List buildAppMessage(String app, String json, int timestampMs) {
  final msg = Uint8List.fromList(utf8.encode(json));
  return ubjsonEncode({
    'from': 'phone',
    'to': app,
    'body': {
      'tag': 'message',
      'content': {
        'app': app,
        'total': msg.length,
        'msg': msg,
        'index': msg.length,
        'timestamp': timestampMs,
      },
    },
  });
}

/// `{"intent":30500,"data":{"enable":E,"speak":0},"taskId":-1}`, the stock
/// app's `toRealtimeHeartEnableMsg` sent with `sendMsgWithoutResult`.
String realtimeHeartJson({required bool enable}) => jsonEncode({
  'intent': intentRealtimeHeart,
  'data': {'enable': enable ? 1 : 0, 'speak': 0},
  'taskId': -1,
});
