import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:watch_health/backend/analytics/history.dart';
import 'package:watch_health/backend/models/metric.dart';

/// Tiny animated area line for tiles.
class Spark extends StatelessWidget {
  const Spark({super.key, required this.values, required this.color});
  final List<int> values;
  final Color color;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 1200),
    curve: Curves.easeOutCubic,
    builder: (_, t, _) => CustomPaint(
      size: Size.infinite,
      painter: _LinePainter(
        values: [for (final v in values) v.toDouble()],
        color: color,
        progress: t,
        minimal: true,
      ),
    ),
  );
}

/// Line chart you can scrub with a finger. Shows value and time of the
/// touched point through [onScrub] and a floating label.
class ScrubChart extends StatefulWidget {
  const ScrubChart({
    super.key,
    required this.samples,
    required this.color,
    this.height = 220,
    this.valueLabel,
  });
  final String Function(int value)? valueLabel;
  final List<Sample> samples;
  final Color color;
  final double height;

  @override
  State<ScrubChart> createState() => _ScrubChartState();
}

class _ScrubChartState extends State<ScrubChart> {
  int? _sel;

  String _label(Sample s) {
    String two(int n) => n.toString().padLeft(2, '0');
    final t = s.time;
    final v = widget.valueLabel?.call(s.value) ?? '${s.value}';
    return '$v   ${t.day}/${t.month} ${two(t.hour)}:${two(t.minute)}';
  }

  void _pick(Offset p, double w) {
    final n = widget.samples.length;
    if (n == 0) return;
    final i = ((p.dx / w) * (n - 1)).round().clamp(0, n - 1);
    if (i != _sel) setState(() => _sel = i);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.samples;
    if (s.length < 2) {
      return SizedBox(
        height: widget.height,
        child: const Center(
          child: Text(
            'Not enough data yet',
            style: TextStyle(color: Colors.white54),
          ),
        ),
      );
    }
    final sel = (_sel != null && _sel! < s.length) ? _sel : null;
    return LayoutBuilder(
      builder: (_, box) => GestureDetector(
        onPanStart: (d) => _pick(d.localPosition, box.maxWidth),
        onPanUpdate: (d) => _pick(d.localPosition, box.maxWidth),
        onTapDown: (d) => _pick(d.localPosition, box.maxWidth),
        onPanEnd: (_) => setState(() => _sel = null),
        child: Stack(
          children: [
            SizedBox(
              height: widget.height,
              width: double.infinity,
              child: TweenAnimationBuilder<double>(
                key: ValueKey(s.length ^ s.first.time.millisecondsSinceEpoch),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 1000),
                curve: Curves.easeOutCubic,
                builder: (_, t, _) => CustomPaint(
                  painter: _LinePainter(
                    values: [for (final x in s) x.value.toDouble()],
                    color: widget.color,
                    progress: t,
                    selected: sel,
                  ),
                ),
              ),
            ),
            if (sel != null)
              Positioned(
                top: 0,
                left: (sel / (s.length - 1) * box.maxWidth - 70).clamp(
                  0.0,
                  math.max(0, box.maxWidth - 140),
                ),
                child: Container(
                  width: 140,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: widget.color.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Text(
                    _label(s[sel]),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.values,
    required this.color,
    required this.progress,
    this.minimal = false,
    this.selected,
  });
  final List<double> values;
  final Color color;
  final double progress;
  final bool minimal;
  final int? selected;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final lo = values.reduce(math.min), hi = values.reduce(math.max);
    final span = (hi - lo) == 0 ? 1.0 : hi - lo;
    final padTop = minimal ? 4.0 : 34.0;
    const padBottom = 4.0;
    final h = size.height - padTop - padBottom;
    Offset pt(int i) => Offset(
      i / (values.length - 1) * size.width,
      padTop + h - (values[i] - lo) / span * h,
    );

    if (!minimal) {
      final grid = Paint()
        ..color = Colors.white.withValues(alpha: 0.06)
        ..strokeWidth = 1;
      for (var g = 0; g < 4; g++) {
        final y = padTop + h * g / 3;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
      }
    }

    // Smooth curve through the points, drawn left to right by [progress].
    final path = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (var i = 1; i < values.length; i++) {
      final a = pt(i - 1), b = pt(i);
      final mx = (a.dx + b.dx) / 2;
      path.cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * progress, size.height));
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = minimal ? 2 : 2.6
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = minimal ? 1.8 : 2.2
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    canvas.restore();

    final sel = selected;
    if (sel != null && sel < values.length) {
      final p = pt(sel);
      canvas.drawLine(
        Offset(p.dx, padTop),
        Offset(p.dx, size.height),
        Paint()
          ..color = color.withValues(alpha: 0.5)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(p, 7, Paint()..color = color.withValues(alpha: 0.3));
      canvas.drawCircle(p, 4, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_LinePainter o) =>
      o.progress != progress ||
      o.selected != selected ||
      o.color != color ||
      o.values.length != values.length ||
      (o.values.isNotEmpty && o.values.last != values.last);
}

/// Bars for per-day values; tap a bar to read it.
class DayBars extends StatefulWidget {
  const DayBars({
    super.key,
    required this.days,
    required this.value,
    required this.color,
    this.height = 200,
    this.goal,
  });
  final List<DayPoint> days;
  final double Function(DayPoint) value;
  final Color color;
  final double height;
  final double? goal;

  @override
  State<DayBars> createState() => _DayBarsState();
}

class _DayBarsState extends State<DayBars> {
  int? _sel;

  @override
  Widget build(BuildContext context) {
    final d = widget.days;
    if (d.isEmpty) {
      return SizedBox(
        height: widget.height,
        child: const Center(
          child: Text('No data yet', style: TextStyle(color: Colors.white54)),
        ),
      );
    }
    final vals = [for (final x in d) widget.value(x)];
    final top = [...vals, widget.goal ?? 0].reduce(math.max);
    final sel = (_sel != null && _sel! < d.length) ? _sel : null;
    return LayoutBuilder(
      builder: (_, box) {
        final slot = box.maxWidth / d.length;
        return GestureDetector(
          onTapDown: (e) => setState(
            () => _sel = (e.localPosition.dx / slot).floor().clamp(
              0,
              d.length - 1,
            ),
          ),
          child: SizedBox(
            height: widget.height,
            child: Column(
              children: [
                SizedBox(
                  height: 22,
                  child: sel == null
                      ? null
                      : Center(
                          child: Text(
                            '${d[sel].day.day}/${d[sel].day.month}:  '
                            '${vals[sel].round()}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < d.length; i++)
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: d.length > 14 ? 1 : 4,
                            ),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(
                                begin: 0,
                                end: top == 0 ? 0 : vals[i] / top,
                              ),
                              duration: Duration(milliseconds: 600 + i * 40),
                              curve: Curves.easeOutBack,
                              builder: (_, f, _) => FractionallySizedBox(
                                heightFactor: f.clamp(0.02, 1.0),
                                alignment: Alignment.bottomCenter,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(6),
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        widget.color.withValues(
                                          alpha: i == sel ? 1 : 0.85,
                                        ),
                                        widget.color.withValues(alpha: 0.15),
                                      ],
                                    ),
                                    boxShadow: i == sel
                                        ? [
                                            BoxShadow(
                                              color: widget.color,
                                              blurRadius: 12,
                                              spreadRadius: -2,
                                            ),
                                          ]
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
