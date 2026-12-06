import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/analytics/metric_levels.dart';
import 'package:watch_health/backend/analytics/series.dart';
import 'package:watch_health/backend/models/metric.dart';

Sample s(int day, int min, int v) => Sample(DateTime(2025, 5, day, 0, min), v);

void main() {
  test('series sorts, summarises and groups by day', () {
    final x = MetricSeries.from([
      s(2, 5, 30),
      s(1, 1, 10),
      s(1, 2, 20),
    ], HistoryRange.week);
    expect(x.samples.first.value, 10);
    expect([x.stats!.min, x.stats!.max, x.total], [10, 30, 60]);
    expect(x.daily.length, 2);
    expect(x.bestDay, 30);
    expect(x.dailyAverage, 30);
    expect(x.isEmpty, isFalse);
  });

  test('cumulative series draws running totals', () {
    final x = MetricSeries.from(
      [s(1, 1, 5), s(1, 2, 7), s(1, 3, 8)],
      HistoryRange.today,
      cumulative: true,
    );
    expect(x.points.map((p) => p.value), [5, 12, 20]);
    expect(x.total, 20);
  });

  test('empty series is safe', () {
    final x = MetricSeries.from([], HistoryRange.month);
    expect(x.isEmpty, isTrue);
    expect(x.stats, isNull);
    expect(x.bestDay, 0);
    expect(x.dailyAverage, 0);
  });

  test('long series is reduced for charts', () {
    final big = [for (var i = 0; i < 2000; i++) s(1, i, 70)];
    expect(
      MetricSeries.from(big, HistoryRange.week).points.length,
      lessThanOrEqualTo(MetricSeries.maxChartPoints),
    );
  });

  test('heart-rate bands for age 30', () {
    final b = HeartRateZones.forAge(30).bands;
    expect(b.map((e) => e.name), [
      'Fitness',
      'Warm-up',
      'Fat burn',
      'Aerobic',
      'Anaerobic',
    ]);
    expect([b.first.fromBpm, b.first.toBpm], [95, 113]);
    expect([b.last.fromBpm, b.last.toBpm], [171, 190]);
  });
}
