import 'dart:math' as math;

/// Immutable complex number supporting Cartesian and polar phasor arithmetic.
///
/// Division uses Smith's algorithm to avoid intermediate overflow/underflow.
class Complex {
  const Complex(this.re, [this.im = 0.0]);

  static const Complex zero = Complex(0.0, 0.0);
  static const Complex one = Complex(1.0, 0.0);
  static const Complex j = Complex(0.0, 1.0);

  factory Complex.fromPolar(double magnitude, double phaseRad) => Complex(
        magnitude * math.cos(phaseRad),
        magnitude * math.sin(phaseRad),
      );

  final double re;
  final double im;

  bool get isFinite => re.isFinite && im.isFinite;

  Complex get conjugate => Complex(re, im == 0.0 ? 0.0 : -im);

  double get abs {
    final a = re.abs();
    final b = im.abs();
    if (a == 0.0) return b;
    if (b == 0.0) return a;
    if (a >= b) {
      final r = b / a;
      return a * math.sqrt(1.0 + r * r);
    } else {
      final r = a / b;
      return b * math.sqrt(1.0 + r * r);
    }
  }

  double get arg => math.atan2(im, re);

  Complex operator +(Complex other) => Complex(re + other.re, im + other.im);

  Complex operator -(Complex other) => Complex(re - other.re, im - other.im);

  Complex operator -() => Complex(
        re == 0.0 ? 0.0 : -re,
        im == 0.0 ? 0.0 : -im,
      );

  Complex operator *(Complex other) => Complex(
        re * other.re - im * other.im,
        re * other.im + im * other.re,
      );

  /// Numerically safe complex division using Smith's method.
  Complex operator /(Complex other) {
    final c = other.re;
    final d = other.im;
    if (c == 0.0 && d == 0.0) {
      return const Complex(double.nan, double.nan);
    }
    if (c.abs() >= d.abs()) {
      final r = d / c;
      final denom = c + d * r;
      return Complex((re + im * r) / denom, (im - re * r) / denom);
    } else {
      final r = c / d;
      final denom = d + c * r;
      return Complex((re * r + im) / denom, (im * r - re) / denom);
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Complex && other.re == re && other.im == im);

  @override
  int get hashCode => Object.hash(re, im);

  @override
  String toString() {
    final r = re == 0.0 ? 0.0 : re;
    final i = im == 0.0 ? 0.0 : im;
    if (i == 0.0) return '$r';
    if (r == 0.0) return '${i}j';
    final sign = i >= 0 ? '+' : '-';
    return '$r $sign ${i.abs()}j';
  }
}
