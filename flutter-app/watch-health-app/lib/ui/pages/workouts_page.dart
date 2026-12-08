import 'package:flutter/material.dart';
import 'package:watch_health/backend/protocol/workout.dart';
import 'package:watch_health/backend/services/health_monitor.dart';
import 'package:watch_health/ui/pages/workout_detail_page.dart';
import 'package:watch_health/ui/theme/theme.dart';
import 'package:watch_health/ui/widgets/fx.dart';

String _two(int n) => n.toString().padLeft(2, '0');
const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String formatDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  return h > 0 ? '${h}h ${_two(m)}m' : '${m}m ${_two(s)}s';
}

String formatKm(int meters) => (meters / 1000).toStringAsFixed(2);

String formatWhen(DateTime s) =>
    '${_wd[s.weekday - 1]} ${s.day}/${s.month}  ${_two(s.hour)}:${_two(s.minute)}';

IconData workoutIcon(int type) => switch (type) {
  1 || 5 || 11 => Icons.directions_run_rounded,
  2 || 13 || 14 || 142 => Icons.directions_walk_rounded,
  3 || 7 || 141 => Icons.directions_bike_rounded,
  6 || 8 => Icons.pool_rounded,
  _ => Icons.fitness_center_rounded,
};

/// Workouts read from the watch (during the normal sync), newest first.
class WorkoutsPage extends StatelessWidget {
  const WorkoutsPage({super.key, required this.monitor});
  final HealthMonitor monitor;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: monitor,
            builder: (context, _) {
              final list = monitor.workouts.reversed.toList();
              return RefreshIndicator(
                color: Neon.cyan,
                backgroundColor: Neon.surface,
                onRefresh: () async {
                  if (monitor.state == LinkState.connected) {
                    await monitor.syncNow(reason: 'swipe');
                  }
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  children: [
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back_ios_new_rounded),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Text(
                          'Workouts',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Spacer(),
                        if (monitor.workoutsSyncing)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                      ],
                    ),
                    if (monitor.workoutsError != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          monitor.workoutsError!,
                          style: const TextStyle(
                            color: Neon.pink,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    if (list.isEmpty)
                      const GlassCard(
                        glow: Neon.cyan,
                        child: Text(
                          'No workouts yet. They are read from the watch with '
                          'every sync. Pull down to sync now.',
                          style: TextStyle(color: Neon.textDim),
                        ),
                      ),
                    for (final (i, w) in list.indexed)
                      FadeSlideIn(
                        delay: Duration(milliseconds: 50 * i.clamp(0, 10)),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _WorkoutCard(monitor, w),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _WorkoutCard extends StatelessWidget {
  const _WorkoutCard(this.monitor, this.w);
  final HealthMonitor monitor;
  final WorkoutRecord w;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      glow: Neon.cyan,
      radius: 20,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => WorkoutDetailPage(monitor: monitor, workout: w),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(workoutIcon(w.type), color: Neon.cyan),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  w.typeName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                formatWhen(w.start),
                style: const TextStyle(color: Neon.textDim, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 22,
            runSpacing: 8,
            children: [
              if (w.distance > 0)
                _stat('Distance', '${formatKm(w.distance)} km'),
              _stat('Duration', formatDuration(w.duration)),
              if (w.usesPace && w.avgPace > 0)
                _stat('Avg pace', '${formatPace(w.avgPace)} /km'),
              if (w.avgHeart > 0) _stat('Avg HR', '${w.avgHeart} bpm'),
              if (w.calorie > 0) _stat('Calories', '${w.calorie} kcal'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        value,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w300),
      ),
      Text(label, style: const TextStyle(color: Neon.textDim, fontSize: 11)),
    ],
  );
}
