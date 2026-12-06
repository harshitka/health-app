import 'package:flutter/material.dart';

import 'package:watch_health/backend/services/health_monitor.dart';
import 'package:watch_health/backend/analytics/series.dart';
import 'package:watch_health/ui/theme/metric_style.dart';
import 'package:watch_health/ui/theme/theme.dart';
import 'package:watch_health/ui/widgets/charts.dart';
import 'package:watch_health/ui/widgets/fx.dart';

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
  static const _labels = ['Today', '7 days', '30 days'];
  int _range = 0;
  late Future<MetricSeries> _data = _load();

  bool get _isSteps => widget.metric.sumToday;

  Future<MetricSeries> _load() =>
      widget.monitor.loadSeries(widget.metric, HistoryRange.values[_range]);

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
                        for (var i = 0; i < _labels.length; i++)
                          ButtonSegment(value: i, label: Text(_labels[i])),
                      ],
                      selected: {_range},
                      onSelectionChanged: (s) => setState(() {
                        _range = s.first;
                        _data = _load();
                      }),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FutureBuilder<MetricSeries>(
                    future: _data,
                    builder: (context, snap) {
                      final series = snap.data;
                      if (series == null) {
                        return const Padding(
                          padding: EdgeInsets.all(48),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      return AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
                        child: KeyedSubtree(
                          key: ValueKey(_range),
                          child: _body(context, style, series),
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

  Widget _body(BuildContext context, MetricStyle style, MetricSeries series) {
    final days = series.daily;
    final st = series.stats;
    final c = style.color;
    final multiDay = series.range != HistoryRange.today;

    final Widget chart = (_isSteps && multiDay)
        ? DayBars(
            days: days,
            value: (d) => d.sum.toDouble(),
            color: c,
            goal: style.goal,
          )
        : ScrubChart(samples: series.points, color: c);

    final stats = <(String, String)>[
      if (_isSteps) ...[
        ('Total', '${series.total}'),
        if (days.isNotEmpty) ('Daily avg', '${series.dailyAverage.round()}'),
        if (days.isNotEmpty) ('Best day', '${series.bestDay}'),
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
        if (multiDay && days.isNotEmpty) ...[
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
