import 'package:flutter/material.dart';
import 'package:watch_health/backend/protocol/tsdb.dart';
import 'package:watch_health/ui/theme/theme.dart';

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
