import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/services/health_monitor.dart';

void main() {
  test('steps metric sums today and ignores other days', () {
    final m = Metric('Steps', '', sumToday: true);
    expect(m.displayValue, isNull);
    final now = DateTime.now();
    m.add(Sample(now.subtract(const Duration(days: 1)), 999));
    m.add(Sample(DateTime(now.year, now.month, now.day, 0, 1), 100));
    m.add(Sample(DateTime(now.year, now.month, now.day, 0, 9), 50));
    // re-synced record for the same start replaces, not double counts
    m.add(Sample(DateTime(now.year, now.month, now.day, 0, 9), 60));
    expect(m.displayValue, 160);
  });

  test('normal metric shows the latest sample', () {
    final m = Metric('SpO2', '%');
    m.add(Sample(DateTime(2026, 1, 1, 10), 97));
    m.add(Sample(DateTime(2026, 1, 1, 9), 95));
    expect(m.displayValue, 97);
  });
}
