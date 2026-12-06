import 'dart:convert';
import 'dart:typed_data';

/// UBJSON codec matching the encoder bundled in the stock app (py-ubjson,
/// `dumpb` defaults: no container counts, insertion-ordered keys, float64).
///
/// Dart mapping: null, bool, int, double, String, Uint8List (byte array),
/// List, `Map<String, Object?>`.
class UbjsonException implements Exception {
  UbjsonException(this.message);
  final String message;
  @override
  String toString() => 'UbjsonException: $message';
}

Uint8List ubjsonEncode(Object? value) {
  final b = BytesBuilder();
  _encode(b, value);
  return b.toBytes();
}

Object? ubjsonDecode(List<int> data) {
  final r = _Reader(data is Uint8List ? data : Uint8List.fromList(data));
  final v = r.value();
  return v;
}

// ---- encoder ---------------------------------------------------------------

void _encode(BytesBuilder b, Object? v) {
  if (v == null) {
    b.addByte(0x5A); // Z
  } else if (v is bool) {
    b.addByte(v ? 0x54 : 0x46); // T / F
  } else if (v is int) {
    _encodeInt(b, v);
  } else if (v is double) {
    if (v == 0) {
      b.addByte(0x64); // d (float32 zero, as py-ubjson does)
      b.add((ByteData(4)..setFloat32(0, 0)).buffer.asUint8List());
    } else if (v.isNaN || v.isInfinite) {
      b.addByte(0x5A);
    } else {
      b.addByte(0x44); // D
      b.add((ByteData(8)..setFloat64(0, v)).buffer.asUint8List());
    }
  } else if (v is String) {
    final e = utf8.encode(v);
    if (e.length == 1) {
      b.addByte(0x43); // C
    } else {
      b.addByte(0x53); // S
      _encodeLength(b, e.length);
    }
    b.add(e);
  } else if (v is Uint8List) {
    b.add(const [0x5B, 0x24, 0x55, 0x23]); // [ $ U #
    _encodeLength(b, v.length);
    b.add(v);
  } else if (v is Map) {
    b.addByte(0x7B); // {
    v.forEach((k, val) {
      if (k is! String) throw UbjsonException('map keys must be strings');
      final e = utf8.encode(k);
      _encodeLength(b, e.length);
      b.add(e);
      _encode(b, val);
    });
    b.addByte(0x7D); // }
  } else if (v is Iterable) {
    b.addByte(0x5B); // [
    for (final x in v) {
      _encode(b, x);
    }
    b.addByte(0x5D); // ]
  } else {
    throw UbjsonException('cannot encode ${v.runtimeType}');
  }
}

/// Lengths below 256 use a `U` byte; longer ones use the int rules.
void _encodeLength(BytesBuilder b, int n) {
  if (n < 256) {
    b.addByte(0x55);
    b.addByte(n);
  } else {
    _encodeInt(b, n);
  }
}

void _encodeInt(BytesBuilder b, int v) {
  final bd = ByteData(8);
  if (v >= 0) {
    if (v < 1 << 8) {
      b.add([0x55, v]); // U uint8
    } else if (v < 1 << 15) {
      bd.setInt16(0, v);
      b.addByte(0x49); // I int16
      b.add(bd.buffer.asUint8List(0, 2));
    } else if (v < 1 << 31) {
      bd.setInt32(0, v);
      b.addByte(0x6C); // l int32
      b.add(bd.buffer.asUint8List(0, 4));
    } else {
      bd.setInt64(0, v);
      b.addByte(0x4C); // L int64
      b.add(bd.buffer.asUint8List(0, 8));
    }
  } else if (v >= -(1 << 7)) {
    bd.setInt8(0, v);
    b.addByte(0x69); // i int8
    b.add(bd.buffer.asUint8List(0, 1));
  } else if (v >= -(1 << 15)) {
    bd.setInt16(0, v);
    b.addByte(0x49);
    b.add(bd.buffer.asUint8List(0, 2));
  } else if (v >= -(1 << 31)) {
    bd.setInt32(0, v);
    b.addByte(0x6C);
    b.add(bd.buffer.asUint8List(0, 4));
  } else {
    bd.setInt64(0, v);
    b.addByte(0x4C);
    b.add(bd.buffer.asUint8List(0, 8));
  }
}

// ---- decoder ---------------------------------------------------------------

class _Reader {
  _Reader(this.d) : bd = ByteData.sublistView(d);
  final Uint8List d;
  final ByteData bd;
  int i = 0;

  int byte() {
    if (i >= d.length) throw UbjsonException('unexpected end of data');
    return d[i++];
  }

  Uint8List take(int n) {
    if (n < 0 || i + n > d.length) {
      throw UbjsonException('length $n exceeds data');
    }
    final out = Uint8List.sublistView(d, i, i + n);
    i += n;
    return out;
  }

  int marker() {
    var m = byte();
    while (m == 0x4E) {
      m = byte(); // N = no-op
    }
    return m;
  }

  Object? value([int? m]) => typed(m ?? marker());

  Object? typed(int m) {
    switch (m) {
      case 0x5A: // Z
        return null;
      case 0x54:
        return true;
      case 0x46:
        return false;
      case 0x69: // i
      case 0x55: // U
      case 0x49: // I
      case 0x6C: // l
      case 0x4C: // L
        return integer(m);
      case 0x64: // d
        final v = bd.getFloat32(i);
        i += 4;
        return v;
      case 0x44: // D
        final v = bd.getFloat64(i);
        i += 8;
        return v;
      case 0x48: // H high-precision number, returned as its text
        return utf8.decode(take(length()));
      case 0x43: // C
        return String.fromCharCode(byte());
      case 0x53: // S
        return utf8.decode(take(length()));
      case 0x5B: // [
        return array();
      case 0x7B: // {
        return object();
      default:
        throw UbjsonException(
          'unknown marker 0x${m.toRadixString(16)} at ${i - 1}',
        );
    }
  }

  int integer(int m) {
    late int v;
    switch (m) {
      case 0x69:
        v = bd.getInt8(i);
        i += 1;
      case 0x55:
        v = bd.getUint8(i);
        i += 1;
      case 0x49:
        v = bd.getInt16(i);
        i += 2;
      case 0x6C:
        v = bd.getInt32(i);
        i += 4;
      case 0x4C:
        v = bd.getInt64(i);
        i += 8;
      default:
        throw UbjsonException('expected an integer marker');
    }
    if (i > d.length) throw UbjsonException('unexpected end of data');
    return v;
  }

  int length() {
    final n = integer(marker());
    if (n < 0) throw UbjsonException('negative length');
    return n;
  }

  /// Reads optional `$type` and `#count` container headers.
  (int?, int?) header() {
    int? type;
    int? count;
    if (i < d.length && d[i] == 0x24) {
      i++;
      type = byte();
      if (byte() != 0x23) throw UbjsonException(r'$ without #');
      count = length();
    } else if (i < d.length && d[i] == 0x23) {
      i++;
      count = length();
    }
    return (type, count);
  }

  Object array() {
    final (type, count) = header();
    if (type == 0x55 && count != null) {
      return Uint8List.fromList(take(count)); // byte array
    }
    final out = <Object?>[];
    if (count != null) {
      for (var k = 0; k < count; k++) {
        out.add(type != null ? typed(type) : value());
      }
      return out;
    }
    while (true) {
      final m = marker();
      if (m == 0x5D) return out;
      out.add(value(m));
    }
  }

  Map<String, Object?> object() {
    final (type, count) = header();
    final out = <String, Object?>{};
    String key() => utf8.decode(take(length()));
    if (count != null) {
      for (var k = 0; k < count; k++) {
        final kk = key();
        out[kk] = type != null ? typed(type) : value();
      }
      return out;
    }
    while (true) {
      if (i < d.length && d[i] == 0x7D) {
        i++;
        return out;
      }
      final kk = key();
      out[kk] = value();
    }
  }
}
