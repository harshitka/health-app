import 'package:watch_health/backend/analytics/history.dart';
import 'package:watch_health/backend/models/metric.dart';

/// Time ranges the history views offer.
enum HistoryRange {
  today(1),
  week(7),
  month(30);

  const HistoryRange(this.days);
  final int days;
}

/// Everything a chart or history screen needs for one metric and range,
/// computed once so the UI only draws it.
class MetricSeries {
  MetricSeries._({
    required this.range,
    required this.cumulative,
    required this.samples,
    required this.points,
    required this.stats,
    required this.daily,
  });

  final HistoryRange range;

  /// True for totals such as steps: [points] are running sums.
  final bool cumulative;

  /// Raw samples, oldest first.
  final List<Sample> samples;

  /// Samples reduced to at most [maxChartPoints] for line charts.
  final List<Sample> points;

  /// Min, average, max of the raw samples. Null when there are none.
  final Stats? stats;

  /// One entry per calendar day, oldest first.
  final List<DayPoint> daily;

  static const maxChartPoints = 160;

  bool get isEmpty => samples.isEmpty;

  /// Sum of all sample values (steps total).
  int get total => samples.fold<int>(0, (a, s) => a + s.value);

  /// Average of the daily sums, or 0 with no days.
  double get dailyAverage => daily.isEmpty
      ? 0
      : daily.fold<int>(0, (a, d) => a + d.sum) / daily.length;

  /// Highest daily sum, or 0 with no days.
  int get bestDay => daily.isEmpty
      ? 0
      : daily.map((d) => d.sum).reduce((a, b) => a > b ? a : b);

  /// Builds a series from [samples] (any order is fine; they are sorted).
  factory MetricSeries.from(
    List<Sample> samples,
    HistoryRange range, {
    bool cumulative = false,
  }) {
    final sorted = [...samples]..sort((a, b) => a.time.compareTo(b.time));
    var run = 0;
    final line = cumulative
        ? [for (final s in sorted) Sample(s.time, run += s.value)]
        : sorted;
    return MetricSeries._(
      range: range,
      cumulative: cumulative,
      samples: sorted,
      points: downsample(line, maxChartPoints),
      stats: statsOf(sorted),
      daily: dailyPoints(sorted),
    );
  }
}
