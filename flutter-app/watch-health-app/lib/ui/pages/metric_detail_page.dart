import 'package:flutter/material.dart';

import '../health/health_monitor.dart';
import '../health/history.dart';
import 'metric_style.dart';
import 'theme.dart';
import 'widgets/charts.dart';
import 'widgets/fx.dart';

/// History and statistics for one metric.
class MetricDetailPage extends StatefulWidget {
  const MetricDetailPage({
    super.key,
    required this.monitor,
    required this.metric,
  });
  final HealthMonitor monitor;
  final Metric metric;

  @override
  State<MetricDetailPage> createState() => _MetricDetailPageState();
}

class _MetricDetailPageState extends State<MetricDetailPage> {
  static const _ranges = [('Today', 1), ('7 days', 7), ('30 days', 30)];
  int _range = 0;
  late Future<List<Sample>> _data = _load();

  bool get _isSteps => widget.metric.sumToday;

  Future<List<Sample>> _load() {
    final days = _ranges[_range].$2;
    return widget.monitor.history(widget.metric, days);
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
  static const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final m = widget.monitor;
    final metric = widget.metric;
    final style = styleFor(m, metric);
    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: m,
            builder: (context, _) {
              final value = metric.displayValue;
              final level = value == null ? null : metric.levelOf?.call(value);
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                children: [
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back_ios_new_rounded),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Text(
                        style.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FadeSlideIn(
                    child: GlassCard(
                      glow: style.color,
                      child: Row(
                        children: [
                          Hero(
                            tag: 'icon-${metric.id}',
                            child: Icon(
                              style.icon,
                              color: style.color,
                              size: 44,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    CountUp(
                                      value: value,
                                      style: const TextStyle(
                                        fontSize: 48,
                                        fontWeight: FontWeight.w200,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      _isSteps ? 'steps today' : metric.unit,
                                      style: const TextStyle(
                                        color: Neon.textDim,
                                      ),
                                    ),
                                  ],
                                ),
                                if (level != null)
                                  Pill(level, color: levelColor(level)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 80),
                    child: SegmentedButton<int>(
                      showSelectedIcon: false,
                      style: SegmentedButton.styleFrom(
                        selectedBackgroundColor: style.color.withValues(
                          alpha: 0.25,
                        ),
                        selectedForegroundColor: Colors.white,
                      ),
                      segments: [
                        for (var i = 0; i < _ranges.length; i++)
                          ButtonSegment(value: i, label: Text(_ranges[i].$1)),
                      ],
                      selected: {_range},
                      onSelectionChanged: (s) => setState(() {
                        _range = s.first;
                        _data = _load();
                      }),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FutureBuilder<List<Sample>>(
                    future: _data,
                    builder: (context, snap) {
                      // Today uses the live in-memory data; it is newer.
                      final data = _range == 0
                          ? metric.today.toList()
                          : (snap.data ?? const <Sample>[]);
                      if (_range != 0 && !snap.hasData) {
                        return const Padding(
                          padding: EdgeInsets.all(48),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      return AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
                        child: KeyedSubtree(
                          key: ValueKey(_range),
                          child: _body(context, style, data),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    style.blurb,
                    style: const TextStyle(color: Neon.textDim, fontSize: 12),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, MetricStyle style, List<Sample> data) {
    final days = dailyPoints(data);
    final st = statsOf(data);
    final c = style.color;

    Widget chart;
    if (_isSteps && _range > 0) {
      chart = DayBars(
        days: days,
        value: (d) => d.sum.toDouble(),
        color: c,
        goal: style.goal,
      );
    } else if (_isSteps) {
      var run = 0;
      chart = ScrubChart(
        samples: [for (final s in data) Sample(s.time, run += s.value)],
        color: c,
      );
    } else {
      chart = ScrubChart(samples: downsample(data, 160), color: c);
    }

    final stats = <(String, String)>[
      if (_isSteps) ...[
        ('Total', '${data.fold<int>(0, (a, s) => a + s.value)}'),
        if (days.isNotEmpty)
          (
            'Daily avg',
            '${(days.fold<int>(0, (a, d) => a + d.sum) / days.length).round()}',
          ),
        if (days.isNotEmpty)
          (
            'Best day',
            '${days.map((d) => d.sum).reduce((a, b) => a > b ? a : b)}',
          ),
      ] else if (st != null) ...[
        ('Min', '${st.min}'),
        ('Average', st.avg.round().toString()),
        ('Max', '${st.max}'),
      ],
    ];

    return Column(
      children: [
        GlassCard(
          glow: c,
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
          child: chart,
        ),
        const SizedBox(height: 14),
        if (stats.isNotEmpty)
          Row(
            children: [
              for (final (i, (label, v)) in stats.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: GlassCard(
                    glow: c,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      children: [
                        Text(
                          v,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w300,
                          ),
                        ),
                        Text(
                          label,
                          style: const TextStyle(
                            color: Neon.textDim,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        if (_range > 0 && days.isNotEmpty) ...[
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'By day',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 8),
          for (final (i, d) in days.reversed.indexed)
            FadeSlideIn(
              delay: Duration(milliseconds: 40 * i.clamp(0, 12)),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GlassCard(
                  glow: c,
                  radius: 16,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 90,
                        child: Text(
                          '${_wd[d.day.weekday - 1]} ${d.day.day}/${_two(d.day.month)}',
                        ),
                      ),
                      const Spacer(),
                      Text(
                        _isSteps
                            ? '${d.sum} steps'
                            : '${d.stats.min}–${d.stats.max}  ·  avg ${d.stats.avg.round()}',
                        style: TextStyle(color: c),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}
