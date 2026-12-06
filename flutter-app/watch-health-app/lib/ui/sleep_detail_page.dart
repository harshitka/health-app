import 'package:flutter/material.dart';

import '../health/health_monitor.dart';
import '../health/history.dart';
import '../health/sleep_score.dart';
import '../protocol/tsdb.dart';
import 'theme.dart';
import 'widgets/charts.dart';
import 'widgets/fx.dart';

const stageColors = {
  SleepStage.deep: Color(0xFF4F46E5),
  SleepStage.light: Color(0xFF38BDF8),
  SleepStage.rem: Color(0xFFC084FC),
  SleepStage.awake: Color(0xFFFFB020),
  SleepStage.unknown: Colors.grey,
};

String hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
String dur(int minutes) => '${minutes ~/ 60}h ${minutes % 60}m';

/// Colour of a sleep score ring.
Color scoreColor(int s) => s >= 80
    ? Neon.green
    : s >= 60
    ? Neon.violet
    : Neon.amber;

/// Stage bar for one night.
class StageTimeline extends StatelessWidget {
  const StageTimeline({super.key, required this.night, this.height = 16});
  final SleepRecord night;
  final double height;

  @override
  Widget build(BuildContext context) {
    final total = night.end.difference(night.start).inSeconds;
    if (total <= 0 || night.segments.isEmpty) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            for (final seg in night.segments)
              Expanded(
                flex: seg.duration.inSeconds.clamp(1, total),
                child: ColoredBox(color: stageColors[seg.stage]!),
              ),
          ],
        ),
      ),
    );
  }
}

/// Sleep score, stage breakdown and past nights.
class SleepDetailPage extends StatefulWidget {
  const SleepDetailPage({super.key, required this.monitor});
  final HealthMonitor monitor;

  @override
  State<SleepDetailPage> createState() => _SleepDetailPageState();
}

class _SleepDetailPageState extends State<SleepDetailPage> {
  late final Future<List<(SleepRecord, SleepScore?)>> _history = widget.monitor
      .sleepHistory(30);

  static const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final m = widget.monitor;
    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: m,
            builder: (context, _) {
              final n = m.lastNight;
              final sc = m.lastNightScore;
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
                        'Sleep',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (n == null)
                    const GlassCard(
                      glow: Neon.violet,
                      child: Text('No sleep recorded in the last 36 hours.'),
                    )
                  else
                    FadeSlideIn(child: _lastNight(context, n, sc)),
                  const SizedBox(height: 18),
                  Text(
                    'History',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder<List<(SleepRecord, SleepScore?)>>(
                    future: _history,
                    builder: (context, snap) {
                      if (!snap.hasData) {
                        return const Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      return _history30(context, snap.data!);
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _lastNight(BuildContext context, SleepRecord n, SleepScore? sc) {
    return GlassCard(
      glow: Neon.violet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (sc != null)
                Hero(
                  tag: 'icon-sleep',
                  child: RingGauge(
                    progress: sc.score / 100,
                    color: scoreColor(sc.score),
                    size: 104,
                    stroke: 9,
                    child: Material(
                      type: MaterialType.transparency,
                      child: CountUp(
                        value: sc.score,
                        style: const TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w300,
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dur(n.totalMin),
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w200,
                      ),
                    ),
                    Text(
                      '${hm(n.start)} – ${hm(n.end)}',
                      style: const TextStyle(color: Neon.textDim),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          StageTimeline(night: n, height: 18),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _legend('Deep', n.deepMin, SleepStage.deep),
              _legend('Light', n.lightMin, SleepStage.light),
              _legend('REM', n.remMin, SleepStage.rem),
              _legend('Awake', n.awakeMin, SleepStage.awake),
            ],
          ),
          if (sc != null) ...[
            const SizedBox(height: 18),
            const Text(
              'Score breakdown',
              style: TextStyle(color: Neon.textDim),
            ),
            const SizedBox(height: 8),
            _part('Sleep time', 30, dur(sc.sleepMinutes), sc.timeScore),
            _part(
              'Light sleep share',
              25,
              '${sc.lightPercent.toStringAsFixed(0)}%',
              sc.lightScore,
            ),
            _part(
              'Light-sleep runs',
              15,
              'avg ${sc.avgLightRunMinutes.toStringAsFixed(0)} min',
              sc.runScore,
            ),
            _part('Snoring', 20, 'not measured', sc.snoreScore),
            _part(
              'REM share',
              10,
              '${sc.remPercent.toStringAsFixed(0)}%',
              sc.remScore,
            ),
            const SizedBox(height: 8),
            const Text(
              "Huawei Health's method on this watch's sleep stages. The watch "
              'reports no snoring, so it counts as none. The number can differ '
              "from Huawei Health's.",
              style: TextStyle(color: Neon.textDim, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  Widget _legend(String label, int minutes, SleepStage s) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: stageColors[s],
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 5),
      Text('$label ${dur(minutes)}', style: const TextStyle(fontSize: 12)),
    ],
  );

  Widget _part(String name, int weight, String yours, double score) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(name)),
            Text(yours, style: const TextStyle(color: Neon.textDim)),
            SizedBox(
              width: 46,
              child: Text(
                score.toStringAsFixed(0),
                textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        TweenAnimationBuilder<double>(
          tween: Tween(end: score / 100),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: v,
              minHeight: 5,
              backgroundColor: Colors.white12,
              color: Neon.violet,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _history30(
    BuildContext context,
    List<(SleepRecord, SleepScore?)> nights,
  ) {
    if (nights.isEmpty) {
      return const GlassCard(
        glow: Neon.violet,
        child: Text('No saved nights yet. They build up as you sync.'),
      );
    }
    final scored = [
      for (final (r, s) in nights)
        if (s != null)
          DayPoint(
            DateTime(r.end.year, r.end.month, r.end.day),
            Stats(s.score, s.score.toDouble(), s.score, 1),
            s.score,
          ),
    ];
    return Column(
      children: [
        if (scored.length > 1)
          GlassCard(
            glow: Neon.violet,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Sleep score by night',
                  style: TextStyle(color: Neon.textDim, fontSize: 12),
                ),
                const SizedBox(height: 6),
                DayBars(
                  days: scored,
                  value: (d) => d.sum.toDouble(),
                  color: Neon.violet,
                  height: 150,
                  goal: 100,
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        for (final (i, (r, s)) in nights.reversed.indexed)
          FadeSlideIn(
            delay: Duration(milliseconds: 50 * i.clamp(0, 10)),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GlassCard(
                glow: Neon.violet,
                radius: 18,
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Text(
                          '${_wd[r.end.weekday - 1]} ${r.end.day}/${r.end.month}',
                        ),
                        const Spacer(),
                        Text(
                          dur(r.totalMin),
                          style: const TextStyle(color: Neon.textDim),
                        ),
                        if (s != null) ...[
                          const SizedBox(width: 12),
                          Text(
                            '${s.score}',
                            style: TextStyle(
                              color: scoreColor(s.score),
                              fontWeight: FontWeight.w700,
                              fontSize: 18,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    StageTimeline(night: r, height: 8),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
