import 'dart:convert';
import 'dart:typed_data';

/// uRPC / FFI argument type flags.
const int argU8 = 0x01;
const int argU16 = 0x02;
const int argU32 = 0x04;
const int argArray = 0x80;
const int argEditable = 0x40;

/// One FFI argument (little-endian on the wire).
class UrpcArg {
  UrpcArg(this.type, this.value);

  /// A U8 array holding the UTF-8 bytes of [s] (used for function names).
  factory UrpcArg.string(String s) => UrpcArg(argU8 | argArray, utf8.encode(s));
  factory UrpcArg.u8(int v) => UrpcArg(argU8, v);
  factory UrpcArg.u32(int v) => UrpcArg(argU32, v);

  /// An output buffer of [n] bytes that the watch fills in. Only the type and
  /// length go on the wire; the watch returns the filled buffer after the
  /// return value.
  factory UrpcArg.outBuffer(int n) =>
      UrpcArg(argU8 | argArray | argEditable, List<int>.filled(n, 0));

  final int type;

  /// `int` for scalars, `List<int>` of element values for arrays.
  final Object value;

  int get elemSize => type & 0x0F;
  bool get isArray => type & argArray != 0;
  bool get isEditable => type & argEditable != 0;

  Uint8List toBytes() {
    final b = BytesBuilder();
    b.addByte(type);
    if (isArray) {
      final list = value as List<int>;
      final byteLen = list.length * elemSize;
      b.addByte(byteLen & 0xFF);
      b.addByte(byteLen >> 8);
      if (!isEditable) {
        for (final v in list) {
          _putLe(b, v, elemSize);
        }
      }
    } else if (!isEditable) {
      _putLe(b, value as int, elemSize);
    }
    return b.toBytes();
  }

  static void _putLe(BytesBuilder b, int v, int size) {
    for (var i = 0; i < size; i++) {
      b.addByte((v >> (8 * i)) & 0xFF);
    }
  }

  /// Parses consecutive arguments from [raw].
  static List<UrpcArg> parseAll(List<int> raw) {
    final out = <UrpcArg>[];
    var i = 0;
    while (i < raw.length) {
      final t = raw[i++];
      final size = t & 0x0F;
      if (size == 0) break;
      if (t & argArray != 0) {
        if (i + 2 > raw.length) break;
        final byteLen = raw[i] | (raw[i + 1] << 8);
        i += 2;
        if (i + byteLen > raw.length) break;
        final vals = <int>[];
        for (var k = 0; k < byteLen; k += size) {
          vals.add(_getLe(raw, i + k, size));
        }
        i += byteLen;
        out.add(UrpcArg(t, vals));
      } else {
        if (i + size > raw.length) break;
        out.add(UrpcArg(t, _getLe(raw, i, size)));
        i += size;
      }
    }
    return out;
  }

  static int _getLe(List<int> r, int at, int size) {
    var v = 0;
    for (var i = 0; i < size; i++) {
      v |= r[at + i] << (8 * i);
    }
    return v;
  }

  @override
  String toString() => isArray
      ? 'Arg[${(value as List<int>).length}]'
            '(${_tryUtf8(value as List<int>)})'
      : 'Arg($value)';

  static String _tryUtf8(List<int> v) {
    try {
      return utf8.decode(v);
    } catch (_) {
      return v.map((e) => e.toRadixString(16).padLeft(2, '0')).join(' ');
    }
  }
}

/// Request payload: `serviceName \0 | version | input`.
Uint8List buildUrpcRequest(String name, int version, List<int> input) {
  final b = BytesBuilder();
  b.add(utf8.encode(name));
  b.addByte(0);
  b.addByte(version);
  b.add(input);
  return b.toBytes();
}

/// Input for the `ffi` service: the function name followed by its arguments.
Uint8List buildFfiInput(String func, List<UrpcArg> args) {
  final b = BytesBuilder();
  b.add(UrpcArg.string(func).toBytes());
  for (final a in args) {
    b.add(a.toBytes());
  }
  return b.toBytes();
}
