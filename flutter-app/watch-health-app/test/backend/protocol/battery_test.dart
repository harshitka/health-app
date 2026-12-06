import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/protocol/app_messages.dart';
import 'package:watch_health/backend/protocol/byte_link.dart';
import 'package:watch_health/backend/protocol/d2d.dart';
import 'package:watch_health/backend/protocol/mcf_frame.dart';
import 'package:watch_health/backend/protocol/ubjson.dart';
import 'package:watch_health/backend/protocol/urpc.dart';
import 'package:watch_health/backend/protocol/watch_session.dart';

String toHex(List<int> b) =>
    b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

// getBattery request built with the stock app's py-ubjson + mcf code:
// {"intent":20300,"data":{},"taskId":1} to "launcher", timestamp 1700000000123.
const goldBatteryFrame =
    'fc00c5010001000100106d73675f726563765f75626a736f6e00017b550466726f6d53550570686f6e655502746f5355086c61756e636865725504626f64797b55037461675355076d6573736167655507636f6e74656e747b55036170705355086c61756e636865725505746f74616c552555036d73675b24552355257b22696e74656e74223a32303330302c2264617461223a7b7d2c227461736b4964223a317d5505696e6465785525550974696d657374616d704c0000018bcfe5687b7d7d7d93eacf';

class FakeWatch implements ByteLink {
  final _in = StreamController<List<int>>.broadcast();
  final List<List<int>> written = [];
  Object? batteryData = {'battery': 76, 'chargeState': 0};
  @override
  Stream<List<int>> get incoming => _in.stream;
  @override
  Future<void> write(List<int> data) async {
    written.add(data);
    final req = D2dPacket.decode(McfFrameDecoder().add(data).first)!;
    if (req.type != D2dType.req) return;
    _in.add(
      encodeMcfFrame(
        D2dPacket(
          src: 1,
          dst: 0,
          id: req.id,
          type: D2dType.rsp,
          payload: [0, appSendMsgSuccess],
        ).encode(),
        1,
      ),
    );
    final p = req.payload;
    final body = ubjsonDecode(p.sublist(p.indexOf(0) + 2)) as Map;
    final content = (body['body'] as Map)['content'] as Map;
    final sent = jsonDecode(utf8.decode(content['msg'] as List<int>)) as Map;
    if (sent['intent'] != intentBattery || batteryData == null) return;
    final inner = ubjsonEncode(
      jsonEncode({
        'intent': 20300,
        'data': batteryData,
        'taskId': sent['taskId'],
      }),
    );
    final inp = ubjsonEncode({
      'from': 'launcher',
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
    _in.add(
      encodeMcfFrame(
        D2dPacket(
          src: 1,
          dst: 0,
          id: 60,
          type: D2dType.req,
          needRsp: true,
          payload: buildUrpcRequest('msg_send_ubjson', 1, inp),
        ).encode(),
        2,
      ),
    );
  }
}

void main() {
  test('getBattery sends the stock request byte for byte', () async {
    final w = FakeWatch();
    final s = WatchSession(w, nowMs: () => 1700000000123);
    final b = await s.getBattery();
    expect(toHex(w.written.first), goldBatteryFrame);
    expect(b!.percent, 76);
    expect(b.stateLabel, 'not charging');
    await s.dispose();
  });

  test('getBattery accepts data sent as a JSON string', () async {
    final w = FakeWatch()..batteryData = '{"battery":100,"chargeState":2}';
    final s = WatchSession(w);
    final b = await s.getBattery();
    expect(b!.percent, 100);
    expect(b.full, isTrue);
    await s.dispose();
  });

  test('charge state labels', () {
    expect(BatteryInfo(50, 1).charging, isTrue);
    expect(BatteryInfo(50, 1).stateLabel, 'charging');
    expect(BatteryInfo(50, null).stateLabel, '');
    expect(BatteryInfo(50, 7).stateLabel, 'state 7');
  });
}
