import 'dart:typed_data';

import 'package:watch_health/backend/protocol/crc16.dart';

const int mcfHead = 0xFC;
const int mcfEnd = 0xCF;
const int mcfHeaderLen = 5; // FC, len(2), frameId, 0
const int mcfTrailerLen = 3; // crc(2), CF
const int mcfMinFrameLen = mcfHeaderLen + mcfTrailerLen;

/// Wraps [payload] in an MCF frame:
/// `FC | len(2, BE) | frameId | 0 | payload | CRC16(2, BE) | CF`.
/// The length covers the whole frame; the CRC covers bytes from `len` to the
/// end of the payload.
Uint8List encodeMcfFrame(List<int> payload, int frameId) {
  final total = mcfMinFrameLen + payload.length;
  if (total > 0xFFFF) {
    throw ArgumentError('payload too large for one MCF frame');
  }
  final f = Uint8List(total);
  f[0] = mcfHead;
  f[1] = total >> 8;
  f[2] = total & 0xFF;
  f[3] = frameId & 0xFF;
  f[4] = 0;
  f.setRange(mcfHeaderLen, mcfHeaderLen + payload.length, payload);
  final crc = crc16Modbus(f, 1, total - mcfTrailerLen);
  f[total - 3] = crc >> 8;
  f[total - 2] = crc & 0xFF;
  f[total - 1] = mcfEnd;
  return f;
}

/// Reassembles MCF frames from an arbitrary byte stream. Handles frames split
/// across reads, several frames in one read, and resynchronises after garbage
/// or CRC failures.
class McfFrameDecoder {
  final List<int> _buf = [];
  int crcErrors = 0;

  /// Feeds [chunk] and returns the payloads of all complete, valid frames.
  List<Uint8List> add(List<int> chunk) {
    _buf.addAll(chunk);
    final out = <Uint8List>[];
    while (true) {
      final head = _buf.indexOf(mcfHead);
      if (head < 0) {
        _buf.clear();
        break;
      }
      if (head > 0) _buf.removeRange(0, head);
      if (_buf.length < 3) break;
      final len = (_buf[1] << 8) | _buf[2];
      if (len < mcfMinFrameLen) {
        _buf.removeAt(0);
        continue;
      }
      if (_buf.length < len) break;
      final ok =
          _buf[len - 1] == mcfEnd &&
          crc16Modbus(_buf, 1, len - mcfTrailerLen) ==
              ((_buf[len - 3] << 8) | _buf[len - 2]);
      if (ok) {
        out.add(
          Uint8List.fromList(_buf.sublist(mcfHeaderLen, len - mcfTrailerLen)),
        );
        _buf.removeRange(0, len);
      } else {
        crcErrors++;
        _buf.removeAt(0); // resync on the next FC
      }
    }
    return out;
  }
}
