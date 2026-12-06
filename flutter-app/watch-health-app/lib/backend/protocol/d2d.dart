import 'dart:typed_data';

/// Transport-layer protocol byte that precedes every D2D packet.
const int protoD2d = 1;

enum D2dType { req, rsp, ack, broadcast, proxy }

/// D2D packet: `src | dst | pktId | info | payload`, where
/// `info = type<<6 | needAck<<5 | needRsp<<4 | priority<<2 | reserve`.
class D2dPacket {
  D2dPacket({
    required this.src,
    required this.dst,
    required this.id,
    required this.type,
    this.needAck = false,
    this.needRsp = false,
    this.priority = 0,
    this.reserve = 0,
    List<int> payload = const [],
  }) : payload = Uint8List.fromList(payload);

  final int src;
  final int dst;
  final int id;
  final D2dType type;
  final bool needAck;
  final bool needRsp;
  final int priority;
  final int reserve;
  final Uint8List payload;

  /// Bytes carried inside an MCF frame (protocol byte included).
  Uint8List encode() {
    final b = BytesBuilder();
    b.addByte(protoD2d);
    b.addByte(src);
    b.addByte(dst);
    b.addByte(id);
    b.addByte(
      (type.index << 6) |
          ((needAck ? 1 : 0) << 5) |
          ((needRsp ? 1 : 0) << 4) |
          ((priority & 3) << 2) |
          (reserve & 3),
    );
    b.add(payload);
    return b.toBytes();
  }

  /// Parses an MCF payload. Returns null if it is not a D2D packet.
  static D2dPacket? decode(List<int> raw) {
    if (raw.length < 5 || raw[0] != protoD2d) return null;
    final info = raw[4];
    final t = info >> 6;
    if (t >= D2dType.values.length) return null;
    return D2dPacket(
      src: raw[1],
      dst: raw[2],
      id: raw[3],
      type: D2dType.values[t],
      needAck: (info >> 5) & 1 == 1,
      needRsp: (info >> 4) & 1 == 1,
      priority: (info >> 2) & 3,
      reserve: info & 3,
      payload: raw.sublist(5),
    );
  }
}
