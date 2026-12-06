import 'package:flutter/material.dart';

import '../../health/sleep_score.dart';
import '../../protocol/tsdb.dart';

/// Last night's sleep: duration, stage breakdown and a stage timeline.
class SleepCard extends StatelessWidget {
  const SleepCard({
    super.key,
    required this.night,
    required this.naps,
    this.score,
    this.synced,
    this.error,
  });

  final SleepRecord? night;
  final List<SleepRecord> naps;
  final SleepScore? score;
  final DateTime? synced;
  final String? error;

  static const stageColors = {
    SleepStage.deep: Color(0xFF3949AB),
    SleepStage.light: Color(0xFF64B5F6),
    SleepStage.rem: Color(0xFFBA68C8),
    SleepStage.awake: Color(0xFFFFB74D),
    SleepStage.unknown: Colors.grey,
  };

  static String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static String _dur(int minutes) => '${minutes ~/ 60}h ${minutes % 60}m';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final n = night;
    final napMin = naps.fold<int>(0, (a, r) => a + r.totalMin);
    final status = [
      if (synced != null) 'synced ${_hm(synced!)}',
      ?error,
    ].join(' · ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sleep', style: text.labelLarge),
            if (n == null)
              Text(
                status.isEmpty ? 'no sleep recorded in the last 36 h' : status,
                style: text.bodySmall,
              )
            else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_dur(n.totalMin), style: text.headlineSmall),
                        Text(
                          '${_hm(n.start)} – ${_hm(n.end)}'
                          '${status.isEmpty ? '' : ' · $status'}',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (score != null) _ScoreBadge(score: score!),
                ],
              ),
              const SizedBox(height: 8),
              _Timeline(night: n),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _legend('Deep', n.deepMin, SleepStage.deep),
                  _legend('Light', n.lightMin, SleepStage.light),
                  _legend('REM', n.remMin, SleepStage.rem),
                  _legend('Awake', n.awakeMin, SleepStage.awake),
                ],
              ),
            ],
            if (naps.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Naps: ${naps.length} (${_dur(napMin)})',
                style: text.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _legend(String label, int minutes, SleepStage stage) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 10, height: 10, color: stageColors[stage]),
      const SizedBox(width: 4),
      Text('$label ${_dur(minutes)}'),
    ],
  );
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.night});
  final SleepRecord night;

  @override
  Widget build(BuildContext context) {
    final total = night.end.difference(night.start).inSeconds;
    if (total <= 0 || night.segments.isEmpty) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 16,
        child: Row(
          children: [
            for (final seg in night.segments)
              Expanded(
                flex: seg.duration.inSeconds.clamp(1, total),
                child: Container(color: SleepCard.stageColors[seg.stage]),
              ),
          ],
        ),
      ),
    );
  }
}

/// The sleep score; tap for how it is made up.
class _ScoreBadge extends StatelessWidget {
  const _ScoreBadge({required this.score});
  final SleepScore score;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => _ScoreBreakdown(score: score),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${score.score}',
              style: text.headlineMedium?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Sleep score', style: text.labelSmall),
                const SizedBox(width: 2),
                Icon(
                  Icons.info_outline,
                  size: 12,
                  color: text.labelSmall?.color,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ScoreBreakdown extends StatelessWidget {
  const _ScoreBreakdown({required this.score});
  final SleepScore score;

  static String _dur(int m) => '${m ~/ 60}h ${m % 60}m';

  @override
  Widget build(BuildContext context) {
    final rows = [
      ('Sleep time', 30, _dur(score.sleepMinutes), score.timeScore),
      (
        'Light sleep share',
        25,
        '${score.lightPercent.toStringAsFixed(0)}%',
        score.lightScore,
      ),
      (
        'Light-sleep runs',
        15,
        'avg ${score.avgLightRunMinutes.toStringAsFixed(0)} min',
        score.runScore,
      ),
      ('Snoring', 20, 'not measured', score.snoreScore),
      (
        'REM share',
        10,
        '${score.remPercent.toStringAsFixed(0)}%',
        score.remScore,
      ),
    ];
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text('Sleep score ${score.score}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Table(
              columnWidths: const {
                0: FlexColumnWidth(3),
                1: FlexColumnWidth(1.6),
                2: FlexColumnWidth(2.6),
                3: FlexColumnWidth(1.2),
              },
              children: [
                TableRow(
                  children: [
                    for (final h in ['Part', 'Weight', 'Yours', 'Score'])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(h, style: text.labelSmall),
                      ),
                  ],
                ),
                for (final (name, weight, yours, part) in rows)
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(name),
                      ),
                      Text('$weight%'),
                      Text(yours),
                      Text(part.toStringAsFixed(0)),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              "Calculated with Huawei Health's method, using this watch's "
              'sleep stages. The watch does not report snoring, so it counts as '
              'none. The result can differ from the number Huawei Health shows.',
              style: text.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
