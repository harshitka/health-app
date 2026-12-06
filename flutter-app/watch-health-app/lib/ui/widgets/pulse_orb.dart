import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A rotating 3D wireframe globe drawn with real rotation and perspective.
/// It pulses once per heartbeat at [bpm] (about 72 bpm if unknown).
class PulseOrb extends StatefulWidget {
  const PulseOrb({
    super.key,
    required this.bpm,
    required this.color,
    this.size = 240,
    this.child,
  });
  final int? bpm;
  final Color color;
  final double size;
  final Widget? child;

  @override
  State<PulseOrb> createState() => _PulseOrbState();
}

class _PulseOrbState extends State<PulseOrb> with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  )..repeat();
  late final AnimationController _beat = AnimationController(
    vsync: this,
    duration: _beatDuration(widget.bpm),
  )..repeat();

  static Duration _beatDuration(int? bpm) {
    final b = (bpm == null || bpm < 30 || bpm > 220) ? 72 : bpm;
    return Duration(milliseconds: (60000 / b).round());
  }

  @override
  void didUpdateWidget(PulseOrb old) {
    super.didUpdateWidget(old);
    final d = _beatDuration(widget.bpm);
    if (d != _beat.duration) {
      _beat.duration = d;
      _beat.repeat();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              size: Size.square(widget.size),
              painter: _OrbPainter(_spin, _beat, widget.color),
            ),
          ),
          ?widget.child,
        ],
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  _OrbPainter(this.spin, this.beat, this.color)
    : super(repaint: Listenable.merge([spin, beat]));
  final Animation<double> spin;
  final Animation<double> beat;
  final Color color;

  static final _rnd = math.Random(7);
  // Fixed particles on the sphere surface: (longitude, latitude).
  static final _dots = [
    for (var i = 0; i < 70; i++)
      (_rnd.nextDouble() * 2 * math.pi, math.asin(_rnd.nextDouble() * 2 - 1)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final pulse = math.exp(-beat.value * 5.5); // sharp rise, soft decay
    final r = size.width * 0.34 * (1 + 0.05 * pulse);
    final rot = spin.value * 2 * math.pi;
    const tilt = 0.45;
    final cosT = math.cos(tilt), sinT = math.sin(tilt);

    // Soft glow behind the globe.
    canvas.drawCircle(
      c,
      r * (1.9 + 0.25 * pulse),
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: 0.30 + 0.25 * pulse),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r * 2.1)),
    );

    // Rotate about the vertical axis, tilt about X, apply light perspective.
    (Offset, double) project(double lon, double lat) {
      final x0 = math.cos(lat) * math.sin(lon + rot);
      final z0 = math.cos(lat) * math.cos(lon + rot);
      final y0 = math.sin(lat);
      final y1 = y0 * cosT - z0 * sinT;
      final z1 = y0 * sinT + z0 * cosT;
      final persp = 1 / (1.9 - z1 * 0.5);
      return (c + Offset(x0, -y1) * r * persp * 1.9, z1);
    }

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;

    void poly(List<(double, double)> pts) {
      Offset? prev;
      double prevZ = 0;
      for (final (lon, lat) in pts) {
        final (p, z) = project(lon, lat);
        if (prev != null) {
          final depth = ((z + prevZ) / 2 + 1) / 2; // 0 back .. 1 front
          line.color = color.withValues(alpha: 0.08 + 0.55 * depth);
          canvas.drawLine(prev, p, line);
        }
        prev = p;
        prevZ = z;
      }
    }

    // Latitude rings.
    for (var i = -2; i <= 2; i++) {
      final lat = i * math.pi / 6;
      poly([for (var k = 0; k <= 48; k++) (k / 48 * 2 * math.pi, lat)]);
    }
    // Meridians.
    for (var m = 0; m < 8; m++) {
      final lon = m * math.pi / 4;
      poly([
        for (var k = 0; k <= 40; k++) (lon, -math.pi / 2 + k / 40 * math.pi),
      ]);
    }

    // Surface particles, bigger and brighter when facing us.
    final dot = Paint();
    for (final (lon, lat) in _dots) {
      final (p, z) = project(lon, lat);
      final depth = (z + 1) / 2;
      dot.color = Colors.white.withValues(alpha: 0.15 + 0.75 * depth);
      canvas.drawCircle(p, 0.8 + 1.8 * depth, dot);
    }

    // Two orbit rings circling the globe in different planes.
    void orbit(double inclination, double speed, double phase) {
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      Offset? prev;
      double prevZ = 0;
      for (var k = 0; k <= 90; k++) {
        final a = k / 90 * 2 * math.pi;
        final x = math.cos(a), y = math.sin(a) * math.sin(inclination);
        final z = math.sin(a) * math.cos(inclination);
        // Rotate this ring slowly about the vertical axis.
        final ang = rot * speed + phase;
        final xr = x * math.cos(ang) + z * math.sin(ang);
        final zr = -x * math.sin(ang) + z * math.cos(ang);
        final y1 = y * cosT - zr * sinT;
        final z1 = y * sinT + zr * cosT;
        final persp = 1 / (1.9 - z1 * 0.5);
        final p = c + Offset(xr, -y1) * r * 1.35 * persp * 1.9;
        if (prev != null) {
          final depth = ((z1 + prevZ) / 2 + 1) / 2;
          ring.color = Colors.white.withValues(alpha: 0.05 + 0.4 * depth);
          canvas.drawLine(prev, p, ring);
        }
        prev = p;
        prevZ = z1;
      }
    }

    orbit(0.5, -1.0, 0);
    orbit(1.2, 0.7, 1.6);
  }

  @override
  bool shouldRepaint(_OrbPainter o) => o.color != color;
}
