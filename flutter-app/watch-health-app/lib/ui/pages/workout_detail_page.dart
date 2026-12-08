import 'package:flutter/material.dart';
import 'package:watch_health/backend/analytics/history.dart';
import 'package:watch_health/backend/models/metric.dart';
import 'package:watch_health/backend/protocol/workout.dart';
import 'package:watch_health/backend/services/health_monitor.dart';
import 'package:watch_health/ui/pages/workouts_page.dart';
import 'package:watch_health/ui/theme/theme.dart';
import 'package:watch_health/ui/widgets/charts.dart';
import 'package:watch_health/ui/widgets/fx.dart';

String _mmss(int s) => '${s ~/ 60}\'${(s % 60).toString().padLeft(2, '0')}"';

String _minutes(int s) =>
    s <= 0 ? '0 min' : (s < 60 ? '<1 min' : '${s ~/ 60} min');

/// One workout, laid out like the stock app: summary, heart rate with its
/// zones, pace with zones and km splits, and stride frequency.
class WorkoutDetailPage extends StatefulWidget {
  const WorkoutDetailPage({
    super.key,
    required this.monitor,
    required this.workout,
  });
  final HealthMonitor monitor;
  final WorkoutRecord workout;

  @override
  State<WorkoutDetailPage> createState() => _WorkoutDetailPageState();
}

class _WorkoutDetailPageState extends State<WorkoutDetailPage> {
  late final Future<WorkoutGraph?> _graph = widget.monitor.graphOf(
    widget.workout,
  );
  late final Future<List<WorkoutSplit>> _splits = widget.monitor.splitsOf(
    widget.workout,
  );

  // Stock names, in the order of `heartRateZoneTime` (lowest zone first).
  static const _hrNames = [
    'Warm-up',
    'Fat burning',
    'Aerobic endurance',
    'Anaerobic endurance',
    'Extreme',
  ];
  static const _hrColors = [
    Color(0xFF4FC3F7),
    Color(0xFF8EE36B),
    Color(0xFFFFE066),
    Color(0xFFFFB347),
    Color(0xFFFF6B6B),
  ];

  // Stock names, in the order of `paceZoneTime` (Z1 first).
  static const _paceNames = [
    'Z1: Easy running',
    'Z2: Marathon pace',
    'Z3: Lactate threshold pace',
    'Z4: Anaerobic pace',
    'Z5: High intensity interval',
  ];

  WorkoutRecord get w => widget.workout;

  List<Sample> _series(WorkoutGraph g, List<int> values) {
    final pts = [
      for (var i = 0; i < values.length; i++)
        Sample(g.timeAt(w.start, i), values[i]),
    ];
    return downsample(pts, 160);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      w.typeName,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              FadeSlideIn(child: _hero()),
              const SizedBox(height: 14),
              FadeSlideIn(
                delay: const Duration(milliseconds: 80),
                child: _summary(),
              ),
              const SizedBox(height: 14),
              FutureBuilder<WorkoutGraph?>(
                future: _graph,
                builder: (context, snap) {
                  final g = snap.data;
                  return Column(
                    children: [
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 160),
                        child: _heartCard(g),
                      ),
                      if (w.usesPace) ...[
                        const SizedBox(height: 14),
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 240),
                          child: _paceCard(g),
                        ),
                      ],
                      if (w.maxCadence > 0) ...[
                        const SizedBox(height: 14),
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 320),
                          child: _cadenceCard(g),
                        ),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              _raw(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hero() => GlassCard(
    glow: Neon.cyan,
    child: Row(
      children: [
        Icon(workoutIcon(w.type), color: Neon.cyan, size: 44),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (w.distance > 0)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      formatKm(w.distance),
                      style: const TextStyle(
                        fontSize: 44,
                        fontWeight: FontWeight.w200,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text('km', style: TextStyle(color: Neon.textDim)),
                  ],
                )
              else
                Text(
                  formatDuration(w.duration),
                  style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w200,
                  ),
                ),
              Text(
                formatWhen(w.start),
                style: const TextStyle(color: Neon.textDim),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  String _clock(Duration d) =>
      '${d.inHours.toString().padLeft(2, '0')}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Widget _summary() {
    final items = <(String, String)>[
      ('Workout time', _clock(w.duration)),
      if (w.calorie > 0) ('Calories consumed', '${w.calorie} kcal'),
      if (w.usesPace && w.avgPace > 0) ('Avg pace', _mmss(w.avgPace)),
      if (w.usesPace && w.avgSpeedKmh > 0)
        ('Avg speed', '${w.avgSpeedKmh.toStringAsFixed(2)} km/h'),
      if (w.avgCadence > 0)
        ('Average stride frequency', '${w.avgCadence} steps/min'),
      if (w.avgStepLength > 0)
        ('Average stride length', '${w.avgStepLength} cm'),
      if (w.steps > 0) ('Step count', '${w.steps} steps'),
      if (w.avgHeart > 0) ('Avg heart rate', '${w.avgHeart} bpm'),
      if (w.recoveryTime > 0) ('Recovery time', '${w.recoveryTime} h'),
    ];
    return GlassCard(
      glow: Neon.cyan,
      child: Wrap(
        runSpacing: 16,
        children: [
          for (final (label, value) in items)
            SizedBox(
              width: 150,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w300,
                    ),
                  ),
                  Text(
                    label,
                    style: const TextStyle(color: Neon.textDim, fontSize: 11),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _bigPair(String a, String aLabel, String b, String bLabel) => Row(
    children: [
      Expanded(child: _big(a, aLabel)),
      Expanded(child: _big(b, bLabel)),
    ],
  );

  Widget _big(String v, String label) => Column(
    children: [
      Text(
        v,
        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w200),
      ),
      Text(label, style: const TextStyle(color: Neon.textDim, fontSize: 11)),
    ],
  );

  Widget _chartOrNote(
    WorkoutGraph? g,
    List<Sample> Function(WorkoutGraph) data,
    Color c, {
    String Function(int)? label,
  }) {
    if (g == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(
            'Curve data is read with the next sync.',
            style: TextStyle(color: Neon.textDim, fontSize: 12),
          ),
        ),
      );
    }
    return ScrubChart(
      samples: data(g),
      color: c,
      height: 180,
      valueLabel: label,
    );
  }

  Widget _heartCard(WorkoutGraph? g) {
    return GlassCard(
      glow: Neon.pink,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Heart rate (bpm)', style: TextStyle(color: Neon.textDim)),
          const SizedBox(height: 10),
          _bigPair(
            '${w.avgHeart}',
            'Avg heart rate',
            '${w.hrMax}',
            'Maximum heart rate',
          ),
          const SizedBox(height: 10),
          _chartOrNote(g, (g) => _series(g, g.heartRate), Neon.pink),
          if (w.heartZoneSeconds.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'Heart rate range',
              style: TextStyle(color: Neon.textDim),
            ),
            const SizedBox(height: 6),
            for (var i = w.heartZoneSeconds.length - 1; i >= 0; i--)
              if (i < _hrNames.length)
                _zoneRow(_hrNames[i], w.heartZoneSeconds[i], _hrColors[i]),
          ],
        ],
      ),
    );
  }

  Widget _zoneRow(String name, int seconds, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(name)),
        Text(_minutes(seconds), style: const TextStyle(color: Neon.textDim)),
      ],
    ),
  );

  Widget _paceCard(WorkoutGraph? g) {
    return GlassCard(
      glow: Neon.cyan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Pace (/km)', style: TextStyle(color: Neon.textDim)),
          const SizedBox(height: 10),
          _bigPair(
            _mmss(w.avgPace),
            'Avg pace',
            g == null || g.fastestPace == 0 ? '--' : _mmss(g.fastestPace),
            'Fastest pace (real time)',
          ),
          const SizedBox(height: 10),
          // Speed is charted (higher = faster); the tooltip shows km/h.
          _chartOrNote(
            g,
            (g) => _series(g, g.speed),
            Neon.cyan,
            label: (v) => '${(v * 0.36).toStringAsFixed(1)} km/h',
          ),
          if (w.paceZoneSeconds.any((x) => x > 0)) ...[
            const SizedBox(height: 14),
            const Text('Pace interval', style: TextStyle(color: Neon.textDim)),
            const SizedBox(height: 6),
            for (var i = w.paceZoneSeconds.length - 1; i >= 0; i--)
              if (i < _paceNames.length)
                _zoneRow(_paceNames[i], w.paceZoneSeconds[i], _hrColors[i]),
          ],
          const SizedBox(height: 14),
          _splitsView(),
        ],
      ),
    );
  }

  Widget _splitsView() {
    return FutureBuilder<List<WorkoutSplit>>(
      future: _splits,
      builder: (context, snap) {
        final splits = snap.data ?? const <WorkoutSplit>[];
        if (splits.isEmpty) {
          return const Text(
            'Split details are read with the next sync.',
            style: TextStyle(color: Neon.textDim, fontSize: 12),
          );
        }
        final fastest = fastestSplit(splits);
        final slowest = splits
            .where((s) => !s.partial)
            .fold<int>(1, (a, s) => s.seconds > a ? s.seconds : a);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Split details (1 km)',
                    style: TextStyle(color: Neon.textDim),
                  ),
                ),
                Text(
                  'Fastest ${_mmss(fastest)}',
                  style: const TextStyle(color: Neon.cyan, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final s in splits)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(width: 28, child: Text('${s.index}')),
                    Expanded(
                      child: s.partial
                          ? Text(
                              'Less than 1 km. Time spent ${_mmss(s.seconds)}',
                              style: const TextStyle(
                                color: Neon.textDim,
                                fontSize: 12,
                              ),
                            )
                          : TweenAnimationBuilder<double>(
                              tween: Tween(end: s.seconds / slowest),
                              duration: const Duration(milliseconds: 800),
                              curve: Curves.easeOutCubic,
                              builder: (_, f, _) => Align(
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: f.clamp(0.12, 1.0),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      color:
                                          (s.seconds == fastest
                                                  ? Neon.amber
                                                  : Neon.cyan)
                                              .withValues(alpha: 0.35),
                                    ),
                                    child: Text(
                                      _mmss(s.seconds),
                                      style: const TextStyle(fontSize: 12),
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
        );
      },
    );
  }

  Widget _cadenceCard(WorkoutGraph? g) => GlassCard(
    glow: Neon.amber,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Stride frequency (steps/min)',
          style: TextStyle(color: Neon.textDim),
        ),
        const SizedBox(height: 10),
        _bigPair(
          '${w.avgCadence}',
          'Average stride frequency',
          '${w.maxCadence}',
          'Maximum stride frequency',
        ),
        const SizedBox(height: 10),
        _chartOrNote(g, (g) => _series(g, g.cadence), Neon.amber),
      ],
    ),
  );

  Widget _raw() => Theme(
    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
    child: ExpansionTile(
      title: const Text(
        'All fields from the watch',
        style: TextStyle(color: Neon.textDim, fontSize: 13),
      ),
      children: [
        for (final e in w.raw.entries)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(e.key, style: const TextStyle(fontSize: 12)),
                ),
                Text(
                  '${e.value}',
                  style: const TextStyle(color: Neon.cyan, fontSize: 12),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
