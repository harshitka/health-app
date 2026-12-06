import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/analytics/history.dart';
import 'package:watch_health/backend/models/metric.dart';

Sample s(int day, int hour, int v) => Sample(DateTime(2025, 5, day, hour), v);

void main() {
  test('stats', () {
    expect(statsOf([]), isNull);
    final st = statsOf([s(1, 1, 60), s(1, 2, 80), s(1, 3, 100)])!;
    expect([st.min, st.avg, st.max, st.count], [60, 80.0, 100, 3]);
  });

  test('daily points group by local day and sum', () {
    final d = dailyPoints([s(2, 1, 10), s(1, 23, 5), s(1, 1, 7), s(2, 5, 20)]);
    expect(d.map((x) => x.day.day), [1, 2]);
    expect(d.map((x) => x.sum), [12, 30]);
    expect(d[1].stats.max, 20);
  });

  test('downsample keeps small lists and averages big ones', () {
    final small = [s(1, 1, 1), s(1, 2, 2)];
    expect(identical(downsample(small, 10), small), isTrue);
    final big = [
      for (var i = 0; i < 1000; i++) Sample(DateTime(2025, 1, 1, 0, i), 70),
    ];
    final out = downsample(big, 50);
    expect(out.length, lessThanOrEqualTo(50));
    expect(out.every((x) => x.value == 70), isTrue);
    expect(out.first.time, big.first.time);
  });
}
