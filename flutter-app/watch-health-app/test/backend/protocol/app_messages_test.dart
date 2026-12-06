import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/protocol/app_messages.dart';
import 'package:watch_health/backend/protocol/byte_link.dart';
import 'package:watch_health/backend/protocol/d2d.dart';
import 'package:watch_health/backend/protocol/mcf_frame.dart';
import 'package:watch_health/backend/protocol/ubjson.dart';
import 'package:watch_health/backend/protocol/urpc.dart';
import 'package:watch_health/backend/protocol/watch_session.dart';

List<int> hex(String s) => [
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
];
String toHex(List<int> b) =>
    b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

// Produced by the stock app's bundled py-ubjson / mcf code (see chat).
const goldEnableUbj =
    '7b550466726f6d53550570686f6e655502746f535518636f6d2e7265616c7468726561642e4865617274726174655504626f64797b55037461675355076d6573736167655507636f6e74656e747b5503617070535518636f6d2e7265616c7468726561642e4865617274726174655505746f74616c553a55036d73675b245523553a7b22696e74656e74223a33303530302c2264617461223a7b22656e61626c65223a312c22737065616b223a307d2c227461736b4964223a2d317d5505696e646578553a550974696d657374616d704c0000018bcfe5687b7d7d7d';
const goldEnableFrame =
    'fc00fa010001000100106d73675f726563765f75626a736f6e0001${goldEnableUbj}5b92cf';
// msg_send_ubjson captured from the real watch (RX#11, run 2).
const capturedRx11 =
    'fc00d6190001010012106d73675f73656e645f75626a736f6e00017b550466726f6d5355086c61756e636865725502746f53550d6c6f63616c2e636f6e74726f6c5504626f64797b55037461675355076d6573736167655507636f6e74656e747b550361707053550d6c6f63616c2e636f6e74726f6c55036d73675b24552355295355267b22696e74656e74223a32313330312c2264617461223a22222c227461736b4964223a2d317d550974696d657374616d704c0006618534a1916f5505696e64657855295505746f74616c55297d7d7dc0e6cf';

class FakeLink implements ByteLink {
  final _in = StreamController<List<int>>.broadcast();
  final List<List<int>> written = [];
  void Function(List<int> data)? onWrite;
  @override
  Stream<List<int>> get incoming => _in.stream;
  @override
  Future<void> write(List<int> data) async {
    written.add(data);
    onWrite?.call(data);
  }

  void feed(List<int> d) => _in.add(d);
}

D2dPacket firstPacket(List<int> frame) =>
    D2dPacket.decode(McfFrameDecoder().add(frame).first)!;

/// Builds a watch -> phone msg_send_ubjson frame. The watch wraps the inner
/// JSON as a UBJSON string inside the byte array, as seen on the wire.
List<int> watchMessageFrame(String innerJson, {int id = 7}) {
  final inner = ubjsonEncode(innerJson);
  final input = ubjsonEncode({
    'from': 'launcher',
    'to': 'local.control',
    'body': {
      'tag': 'message',
      'content': {
        'app': 'local.control',
        'msg': inner,
        'timestamp': 42,
        'index': inner.length,
        'total': inner.length,
      },
    },
  });
  final pkt = D2dPacket(
    src: 1,
    dst: 0,
    id: id,
    type: D2dType.req,
    needRsp: true,
    payload: buildUrpcRequest('msg_send_ubjson', 1, input),
  );
  return encodeMcfFrame(pkt.encode(), 9);
}

void main() {
  group('ubjson', () {
    // value -> hex from the stock py-ubjson dumpb
    final cases = <Object?, String>{
      0: '5500',
      255: '55ff',
      256: '490100',
      -1: '69ff',
      -129: '49ff7f',
      40000: '6c00009c40',
      2147483648: '4c0000000080000000',
      1.5: '443ff8000000000000',
      'a': '4361',
      '': '535500',
      null: '5a',
      true: '54',
    };
    cases.forEach((v, h) {
      test('encode $v', () => expect(toHex(ubjsonEncode(v)), h));
      test('decode $v', () => expect(ubjsonDecode(hex(h)), v));
    });
    test('list, map and byte array', () {
      expect(toHex(ubjsonEncode([1, 'x'])), '5b550143785d');
      final m = {
        'k': Uint8List.fromList([0, 1]),
      };
      expect(toHex(ubjsonEncode(m)), '7b55016b5b245523550200017d');
      final back = ubjsonDecode(ubjsonEncode(m)) as Map;
      expect(back['k'], [0, 1]);
    });
    test('rejects truncated data', () {
      expect(
        () => ubjsonDecode([0x53, 0x55, 0x05, 0x61]),
        throwsA(isA<UbjsonException>()),
      );
    });
  });

  test('enable message matches the stock app byte for byte', () {
    expect(
      realtimeHeartJson(enable: true),
      '{"intent":30500,"data":{"enable":1,"speak":0},"taskId":-1}',
    );
    final u = buildAppMessage(
      appHeartRate,
      realtimeHeartJson(enable: true),
      1700000000123,
    );
    expect(toHex(u), goldEnableUbj);
  });

  test(
    'session: setRealtimeHeart sends the stock frame and reads the reply',
    () async {
      final link = FakeLink();
      final s = WatchSession(link, nowMs: () => 1700000000123);
      link.onWrite = (data) {
        final req = firstPacket(data);
        final rsp = D2dPacket(
          src: 1,
          dst: 0,
          id: req.id,
          type: D2dType.rsp,
          payload: [0x00, appSendMsgSuccess],
        );
        link.feed(encodeMcfFrame(rsp.encode(), 1));
      };
      expect(await s.setRealtimeHeart(true), isTrue);
      expect(toHex(link.written.first), goldEnableFrame);
      await s.dispose();
    },
  );

  test(
    'session: decodes the real captured watch message and replies 205',
    () async {
      final link = FakeLink();
      final s = WatchSession(link);
      final got = s.messages.first;
      link.feed(hex(capturedRx11));
      final m = await got.timeout(const Duration(seconds: 1));
      expect(m.from, 'launcher');
      expect(m.intent, 21301);
      expect(m.taskId, -1);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final reply = firstPacket(link.written.single);
      expect(reply.type, D2dType.rsp);
      expect(reply.payload, [appSendMsgSuccess]);
      await s.dispose();
    },
  );

  test('session: live heart rate with data as string or object', () async {
    final link = FakeLink();
    final s = WatchSession(link);
    final got = s.messages.take(2).toList();
    link.feed(
      watchMessageFrame(
        '{"intent":30501,"data":"{\\"heart\\":72}","taskId":-1}',
      ),
    );
    link.feed(
      watchMessageFrame(
        '{"intent":30501,"data":{"heart":75},"taskId":-1}',
        id: 8,
      ),
    );
    final ms = await got.timeout(const Duration(seconds: 1));
    expect(ms.map((m) => m.heartRate), [72, 75]);
    await s.dispose();
  });

  test('receiver reassembles a message split into two chunks', () {
    final r = AppMessageReceiver();
    final inner = ubjsonEncode(
      '{"intent":30501,"data":{"heart":60},"taskId":-1}',
    );
    final half = inner.length ~/ 2;
    Uint8List part(int from, int to) => ubjsonEncode({
      'from': 'w',
      'to': 'local.control',
      'body': {
        'tag': 'message',
        'content': {
          'msg': Uint8List.sublistView(inner, from, to),
          'timestamp': 5,
          'index': to,
          'total': inner.length,
        },
      },
    });
    final (c1, m1) = r.handle(part(0, half));
    expect(m1, isNull);
    expect(c1, appSendMsgFailed); // stock behaviour for intermediate chunks
    final (c2, m2) = r.handle(part(half, inner.length));
    expect(c2, appSendMsgSuccess);
    expect(m2!.heartRate, 60);
  });

  test('garbage input is answered with failed, not a crash', () {
    expect(
      AppMessageReceiver().handle(Uint8List.fromList(utf8.encode('xx'))).$1,
      appSendMsgFailed,
    );
  });
}
