import 'package:flutter/material.dart';

import '../../protocol/tsdb.dart';

/// Last night's sleep: duration, stage breakdown and a stage timeline.
class SleepCard extends StatelessWidget {
  const SleepCard({
    super.key,
    required this.night,
    required this.naps,
    this.synced,
    this.error,
  });

  final SleepRecord? night;
  final List<SleepRecord> naps;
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
              Text(_dur(n.totalMin), style: text.headlineSmall),
              Text(
                '${_hm(n.start)} – ${_hm(n.end)}'
                '${status.isEmpty ? '' : ' · $status'}',
                style: text.bodySmall,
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
