import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/protocol/byte_link.dart';
import 'package:watch_health/backend/protocol/crc16.dart';
import 'package:watch_health/backend/protocol/d2d.dart';
import 'package:watch_health/backend/protocol/mcf_frame.dart';
import 'package:watch_health/backend/protocol/urpc.dart';
import 'package:watch_health/backend/protocol/watch_session.dart';

List<int> hex(String s) => [
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
];
String toHex(List<int> b) =>
    b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

// Reference frames produced by the stock app's own Python (mcf_utils.crc16,
// char_dev framing, D2D and uRPC packing) with phone id 0 and watch id 1.
const goldLinkUp = 'fc001d0100010001001066666900018108005f6c696e6b5f7570be69cf';
const goldLinkUp2 =
    'fc002a020001000101105f6c696e6b5f75703200017b2276657273696f6e223a2036363536307d4256cf';
// `_dev_info("udbd.ver", out[32])`, packet id 3, frame id 4.
const goldDevInfoVer =
    'fc002d0400010001031066666900018109005f6465765f696e666f810900756462642e76657200c1200024cbcf';
const goldPing = 'fc001c0300010001021066666900018105005f70696e6701ff4534cf';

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

void main() {
  test('crc16 matches the stock app (MODBUS)', () {
    expect(crc16Modbus([1, 2, 3, 0x55, 0xAA, 0x10]), 0x3217);
    expect(crc16Modbus(utf8.encode('123456789')), 0x4B37);
  });

  test('frames match the stock app byte for byte', () {
    Uint8List build(int fid, int pid, List<int> payload, bool rsp) {
      final p = D2dPacket(
        src: 0,
        dst: 1,
        id: pid,
        type: D2dType.req,
        needRsp: rsp,
        payload: payload,
      );
      return encodeMcfFrame(p.encode(), fid);
    }

    final linkUp = build(
      1,
      0,
      buildUrpcRequest('ffi', 1, buildFfiInput('_link_up', [])),
      true,
    );
    expect(toHex(linkUp), goldLinkUp);

    final up2 = build(
      2,
      1,
      buildUrpcRequest('_link_up2', 1, utf8.encode('{"version": 66560}')),
      true,
    );
    expect(toHex(up2), goldLinkUp2);

    final ping = build(
      3,
      2,
      buildUrpcRequest('ffi', 1, buildFfiInput('_ping', [UrpcArg.u8(0xFF)])),
      true,
    );
    expect(toHex(ping), goldPing);
  });

  test('dev_info frame matches the stock app, with an output buffer', () {
    final p = D2dPacket(
      src: 0,
      dst: 1,
      id: 3,
      type: D2dType.req,
      needRsp: true,
      payload: buildUrpcRequest(
        'ffi',
        1,
        buildFfiInput('_dev_info', [
          UrpcArg.string('udbd.ver\u0000'),
          UrpcArg.outBuffer(32),
        ]),
      ),
    );
    expect(toHex(encodeMcfFrame(p.encode(), 4)), goldDevInfoVer);
  });

  test('session: devInfo returns the filled buffer', () async {
    final link = FakeLink();
    final s = WatchSession(link);
    link.onWrite = (data) {
      final req = D2dPacket.decode(McfFrameDecoder().add(data).first)!;
      final rsp = D2dPacket(
        src: 1,
        dst: 0,
        id: req.id,
        type: D2dType.rsp,
        payload: [
          ...UrpcArg.u32(5).toBytes(),
          ...UrpcArg(argU8 | argArray, utf8.encode('1.2.3')).toBytes(),
        ],
      );
      link.feed(encodeMcfFrame(rsp.encode(), 1));
    };
    expect(await s.devInfo('udbd.ver'), '1.2.3');
    await s.dispose();
  });

  test('session refuses a malformed _dev_info and sends nothing', () async {
    final link = FakeLink();
    final s = WatchSession(link);
    await expectLater(s.ffi('_dev_info'), throwsArgumentError);
    expect(link.written, isEmpty);
    await s.dispose();
  });

  test('deviceInfo() first frame matches the stock app (udbd.mtu)', () async {
    final link = FakeLink();
    final s = WatchSession(link);
    unawaited(s.deviceInfo().catchError((_) => <String, String>{}));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(
      toHex(link.written.first),
      'fc002d0100010001001066666900018109005f6465765f696e666f810900756462642e6d747500c120004ff8cf',
    );
    await s.dispose();
  });

  test('decoder handles split, joined and corrupted frames', () {
    final a = hex(goldLinkUp);
    final b = hex(goldPing);
    final d = McfFrameDecoder();
    expect(d.add(a.sublist(0, 10)), isEmpty);
    expect(d.add(a.sublist(10)).length, 1);
    expect(d.add([...a, ...b]).length, 2);
    expect(d.add([0x00, 0x11, ...a]).length, 1); // leading garbage
    final bad = [...b]..[10] ^= 0xFF;
    expect(d.add([...bad, ...a]).length, 1); // bad CRC dropped, next kept
    expect(d.crcErrors, 1);
  });

  test('D2D encode/decode round trip', () {
    final p = D2dPacket(
      src: 1,
      dst: 0,
      id: 9,
      type: D2dType.rsp,
      needAck: true,
      needRsp: false,
      priority: 2,
      payload: [1, 2, 3],
    );
    final q = D2dPacket.decode(p.encode())!;
    expect(q.type, D2dType.rsp);
    expect([q.src, q.dst, q.id, q.priority], [1, 0, 9, 2]);
    expect(q.needAck, isTrue);
    expect(q.payload, [1, 2, 3]);
  });

  test('FFI args encode little-endian and parse back', () {
    expect(UrpcArg.u32(0x01020304).toBytes(), [0x04, 0x04, 0x03, 0x02, 0x01]);
    final raw = [...UrpcArg.string('hi').toBytes(), ...UrpcArg.u8(7).toBytes()];
    final args = UrpcArg.parseAll(raw);
    expect(args.length, 2);
    expect(args[0].value, [0x68, 0x69]);
    expect(args[1].value, 7);
  });

  test(
    'session: linkUp sends both requests and completes on responses',
    () async {
      final link = FakeLink();
      final logs = <String>[];
      final s = WatchSession(link, log: logs.add);
      link.onWrite = (data) {
        final req = D2dPacket.decode(McfFrameDecoder().add(data).first)!;
        // watch answers every request with a RSP carrying one U8 result = 0.
        final rsp = D2dPacket(
          src: 1,
          dst: 0,
          id: req.id,
          type: D2dType.rsp,
          payload: UrpcArg.u8(0).toBytes(),
        );
        link.feed(encodeMcfFrame(rsp.encode(), 1));
      };
      await s.linkUp();
      expect(link.written.length, 2);
      expect(toHex(link.written[0]), goldLinkUp);
      expect(toHex(link.written[1]), goldLinkUp2);
      await s.dispose();
    },
  );

  test(
    'session: times out after retries and re-sends the same packet',
    () async {
      final link = FakeLink();
      final s = WatchSession(link);
      await expectLater(
        s.exec('x', [], timeout: const Duration(milliseconds: 50), retries: 1),
        throwsA(isA<RpcTimeout>()),
      );
      expect(link.written.length, 2);
      final ids = link.written
          .map((w) => D2dPacket.decode(McfFrameDecoder().add(w).first)!.id)
          .toList();
      expect(ids[0], ids[1]);
      await s.dispose();
    },
  );

  test('session: answers watch requests with "service not found"', () async {
    final link = FakeLink();
    final s = WatchSession(link);
    final req = D2dPacket(
      src: 1,
      dst: 0,
      id: 5,
      type: D2dType.req,
      needRsp: true,
      payload: buildUrpcRequest('whatever', 1, []),
    );
    link.feed(encodeMcfFrame(req.encode(), 1));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(link.written.length, 1);
    final out = D2dPacket.decode(McfFrameDecoder().add(link.written[0]).first)!;
    expect(out.type, D2dType.rsp);
    expect(out.id, 5);
    expect(utf8.decode(out.payload), 'service not found');
    await s.dispose();
  });
}
