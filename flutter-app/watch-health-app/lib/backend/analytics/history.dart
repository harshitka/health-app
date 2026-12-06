import 'package:watch_health/backend/models/metric.dart';

/// Min, average, max and count of a list of samples.
class Stats {
  const Stats(this.min, this.avg, this.max, this.count);
  final int min;
  final double avg;
  final int max;
  final int count;
}

Stats? statsOf(List<Sample> s) {
  if (s.isEmpty) return null;
  var lo = s.first.value, hi = s.first.value, sum = 0;
  for (final x in s) {
    if (x.value < lo) lo = x.value;
    if (x.value > hi) hi = x.value;
    sum += x.value;
  }
  return Stats(lo, sum / s.length, hi, s.length);
}

/// One calendar day of samples, summarised.
class DayPoint {
  const DayPoint(this.day, this.stats, this.sum);
  final DateTime day; // local midnight
  final Stats stats;
  final int sum;
}

/// Groups [samples] by local calendar day, oldest first.
List<DayPoint> dailyPoints(List<Sample> samples) {
  final byDay = <DateTime, List<Sample>>{};
  for (final s in samples) {
    final t = s.time;
    byDay.putIfAbsent(DateTime(t.year, t.month, t.day), () => []).add(s);
  }
  final days = byDay.keys.toList()..sort();
  return [
    for (final d in days)
      DayPoint(
        d,
        statsOf(byDay[d]!)!,
        byDay[d]!.fold<int>(0, (a, s) => a + s.value),
      ),
  ];
}

/// Reduces [samples] to at most [maxPoints] by averaging equal time slices,
/// so long ranges draw quickly. Returns [samples] unchanged if already small.
List<Sample> downsample(List<Sample> samples, int maxPoints) {
  if (samples.length <= maxPoints || maxPoints < 2) return samples;
  final t0 = samples.first.time.millisecondsSinceEpoch;
  final span = samples.last.time.millisecondsSinceEpoch - t0;
  if (span <= 0) return samples;
  final sums = List<double>.filled(maxPoints, 0);
  final counts = List<int>.filled(maxPoints, 0);
  for (final s in samples) {
    final i = (((s.time.millisecondsSinceEpoch - t0) / span) * (maxPoints - 1))
        .floor();
    sums[i] += s.value;
    counts[i]++;
  }
  final out = <Sample>[];
  for (var i = 0; i < maxPoints; i++) {
    if (counts[i] == 0) continue;
    out.add(
      Sample(
        DateTime.fromMillisecondsSinceEpoch(
          t0 + (span * i / (maxPoints - 1)).round(),
        ),
        (sums[i] / counts[i]).round(),
      ),
    );
  }
  return out;
}
