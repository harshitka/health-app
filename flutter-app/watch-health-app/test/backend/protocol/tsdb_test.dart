import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/protocol/app_messages.dart';
import 'package:watch_health/backend/protocol/byte_link.dart';
import 'package:watch_health/backend/protocol/d2d.dart';
import 'package:watch_health/backend/protocol/mcf_frame.dart';
import 'package:watch_health/backend/protocol/tsdb.dart';
import 'package:watch_health/backend/protocol/ubjson.dart';
import 'package:watch_health/backend/protocol/urpc.dart';
import 'package:watch_health/backend/protocol/watch_session.dart';

String toHex(List<int> b) =>
    b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

// tsdb_query for activity_spo2 built by the stock app's py-ubjson + mcf code.
const goldTsdbFrame =
    'fc00b101000100010010747364625f717565727900017b5504706174685355202f646174612f73686172652f73797374656d2f61637469766974795f73706f32550466726f6d6c6b0cc9005502746f6c6b0e1a7f5505696e64657855005505636f756e7469ff55085f6576656e74496453552430303030303030302d303030302d303030302d303030302d30303030303030303030303155075f6d6f64756c6553550a747364625f71756572797d865ecf';

class FakeLink implements ByteLink {
  final _in = StreamController<List<int>>.broadcast();
  final List<List<int>> written = [];
  void Function(D2dPacket req, Map<String, Object?>? body)? onRequest;
  @override
  Stream<List<int>> get incoming => _in.stream;
  @override
  Future<void> write(List<int> data) async {
    written.add(data);
    final req = D2dPacket.decode(McfFrameDecoder().add(data).first)!;
    if (req.type != D2dType.req) return;
    final p = req.payload;
    final z = p.indexOf(0);
    Map<String, Object?>? body;
    try {
      body = ubjsonDecode(p.sublist(z + 2)) as Map<String, Object?>;
    } catch (_) {}
    onRequest?.call(req, body);
  }

  void reply(D2dPacket req, List<int> payload) => _in.add(
    encodeMcfFrame(
      D2dPacket(
        src: 1,
        dst: 0,
        id: req.id,
        type: D2dType.rsp,
        payload: payload,
      ).encode(),
      1,
    ),
  );

  void push(List<int> frame) => _in.add(frame);
}

List<int> page(List<List<int>> recs, {bool full = false, int result = 0}) =>
    ubjsonEncode({
      'result': result,
      'buf_is_full': full,
      'count': recs.length,
      'records': [
        for (final r in recs) {'ts': r[0], 'd': r[1]},
      ],
    });

void main() {
  test('tsdb_query frame matches the stock app byte for byte', () async {
    final link = FakeLink();
    final s = WatchSession(link);
    link.onRequest = (req, _) => link.reply(req, page([]));
    await s.tsdbQuery(
      TsdbTable.spo2,
      fromSec: 1796000000,
      toSec: 1796086399,
      eventId: '00000000-0000-0000-0000-000000000001',
    );
    expect(toHex(link.written.first), goldTsdbFrame);
    await s.dispose();
  });

  test('tsdb_query pages while buf_is_full and advances index', () async {
    final link = FakeLink();
    final s = WatchSession(link);
    final indexes = <Object?>[];
    link.onRequest = (req, body) {
      indexes.add(body!['index']);
      link.reply(
        req,
        indexes.length == 1
            ? page([
                [100, 97],
                [160, 98],
              ], full: true)
            : page([
                [220, 96],
              ]),
      );
    };
    final recs = await s.tsdbQuery(TsdbTable.spo2, fromSec: 0, toSec: 999);
    expect(indexes, [0, 2]);
    expect(recs.map((r) => r.intValue), [97, 98, 96]);
    expect(recs.first.ts, 100);
    await s.dispose();
  });

  test('tsdb_query with a non-zero result and no records throws', () async {
    final link = FakeLink();
    final s = WatchSession(link);
    link.onRequest = (req, _) => link.reply(req, page([], result: -1));
    await expectLater(
      s.tsdbQuery('missing', fromSec: 0, toSec: 1),
      throwsA(isA<TsdbError>()),
    );
    await s.dispose();
  });

  test('requestAppMessage waits for the reply with the same taskId', () async {
    final link = FakeLink();
    final s = WatchSession(link);
    link.onRequest = (req, body) {
      link.reply(req, [0, appSendMsgSuccess]);
      final content = (body!['body'] as Map)['content'] as Map;
      final sent = jsonDecode(utf8.decode(content['msg'] as List<int>)) as Map;
      expect(sent['intent'], intentActivateDataRequest);
      // the watch answers later with its own message carrying the taskId
      final inner = ubjsonEncode(
        jsonEncode({'intent': 30300, 'data': '', 'taskId': sent['taskId']}),
      );
      final inp = ubjsonEncode({
        'from': 'com.realthread.ActiveRecord',
        'to': 'local.control',
        'body': {
          'tag': 'message',
          'content': {
            'msg': inner,
            'timestamp': 1,
            'index': inner.length,
            'total': inner.length,
          },
        },
      });
      link.push(
        encodeMcfFrame(
          D2dPacket(
            src: 1,
            dst: 0,
            id: 50,
            type: D2dType.req,
            needRsp: true,
            payload: buildUrpcRequest('msg_send_ubjson', 1, inp),
          ).encode(),
          2,
        ),
      );
    };
    final m = await s.requestAppMessage(
      appActiveRecord,
      intentActivateDataRequest,
      {},
    );
    expect(m, isNotNull);
    expect(m!.intent, 30300);
    await s.dispose();
  });

  test('stress and battery messages expose their values', () {
    final st = WatchMessage.parse(
      'w',
      'p',
      '{"intent":30204,"data":{"score":41,"grade":1},"taskId":-1}',
    );
    expect(st.stressScore, 41);
    final b = WatchMessage.parse(
      'w',
      'p',
      '{"intent":20300,"data":"{\\"battery\\":80,\\"chargeState\\":0}","taskId":-1}',
    );
    expect(b.batteryPercent, 80);
  });

  test('record values: numbers, strings, JSON and objects', () {
    int? v(Object? d) => TsdbRecord(0, d).intValue;
    expect(v(72), 72);
    expect(v('98'), 98);
    expect(v({'score': 41, 'grade': 1}), 41);
    expect(v('{"score":35,"grade":0}'), 35);
    expect(v({'x': 'n/a', 'y': 7}), 7);
    expect(v([null, '12']), 12);
    expect(v('sleeping'), isNull);
  });

  test('live message uses the watch timestamp', () {
    final m = WatchMessage.parse(
      'w',
      'p',
      '{"intent":30501,"data":{"heart":61,"timestamp":1796076215.376},"taskId":-1}',
    );
    expect(m.heartRate, 61);
    expect(m.watchTime!.toUtc().millisecondsSinceEpoch, 1796076215376);
  });

  test('activity_motion record from the real watch', () {
    // last record seen on the watch (decoded from UBJSON)
    final m = MotionRecord.parse({
      'sT': 1796070840,
      'sL': [0, 12, 30, 0, 0, 0, 0, 5],
      'cL': [4000, 0, 0, 0, 0, 0, 0, 0],
      'dL': [0, 0, 0, 0, 0, 0, 0, 0],
    })!;
    expect(m.steps, 47);
    expect(m.start.toUtc().millisecondsSinceEpoch ~/ 1000, 1796070780);
    expect(MotionRecord.parse('{"sT":120,"sL":[1,2]}')!.steps, 3);
    expect(MotionRecord.parse({'x': 1}), isNull);
  });
}
