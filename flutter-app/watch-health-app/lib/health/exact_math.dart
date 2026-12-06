import 'dart:typed_data';

/// Fused multiply-add: `a * b + c` with a single rounding, like the ARM64
/// `fmadd` instruction. Dart has no built-in version, and the sleep score
/// needs identical results because it rounds a sum that can fall exactly on a
/// .5 boundary.
///
/// Computed exactly with big integers, then rounded to nearest, ties to even.
double fusedMultiplyAdd(double a, double b, double c) {
  if (!a.isFinite || !b.isFinite || !c.isFinite) return a * b + c;
  if (a == 0 || b == 0) return a * b + c;

  final (ma, ea) = _decompose(a);
  final (mb, eb) = _decompose(b);
  var product = ma * mb;
  var productExp = ea + eb;

  BigInt sum;
  int exp;
  if (c == 0) {
    sum = product;
    exp = productExp;
  } else {
    final (mc, ec) = _decompose(c);
    exp = productExp < ec ? productExp : ec;
    sum = (product << (productExp - exp)) + (mc << (ec - exp));
  }
  if (sum == BigInt.zero) return 0.0;
  return _toDouble(sum, exp);
}

/// Splits a finite double into a signed integer mantissa and an exponent:
/// `value == mantissa * 2^exponent`.
(BigInt, int) _decompose(double x) {
  final bits = (ByteData(8)..setFloat64(0, x)).getInt64(0);
  final negative = bits < 0;
  final expBits = (bits >> 52) & 0x7FF;
  final fraction = bits & 0xFFFFFFFFFFFFF;
  final int mantissa;
  final int exponent;
  if (expBits == 0) {
    mantissa = fraction;
    exponent = -1074;
  } else {
    mantissa = fraction | (1 << 52);
    exponent = expBits - 1075;
  }
  final m = BigInt.from(mantissa);
  return (negative ? -m : m, exponent);
}

/// Rounds `n * 2^exp` to the nearest double (ties to even).
double _toDouble(BigInt n, int exp) {
  final negative = n.isNegative;
  final mag = n.abs();
  final len = mag.bitLength;
  double value;
  int scale = exp;
  if (len <= 53) {
    value = mag.toInt().toDouble();
  } else {
    final shift = len - 53;
    var q = mag >> shift;
    final rem = mag - (q << shift);
    final half = BigInt.one << (shift - 1);
    if (rem > half || (rem == half && q.isOdd)) q += BigInt.one;
    value = q.toInt().toDouble(); // at most 2^53, exactly representable
    scale = exp + shift;
  }
  value = _scaleByPowerOfTwo(value, scale);
  return negative ? -value : value;
}

double _scaleByPowerOfTwo(double v, int e) {
  while (e > 1000) {
    v *= _pow2(1000);
    e -= 1000;
  }
  while (e < -1000) {
    v *= _pow2(-1000);
    e += 1000;
  }
  return v * _pow2(e);
}

/// `2^e` for -1022 <= e <= 1023, built from its bit pattern.
double _pow2(int e) =>
    (ByteData(8)..setInt64(0, (e + 1023) << 52)).getFloat64(0);
