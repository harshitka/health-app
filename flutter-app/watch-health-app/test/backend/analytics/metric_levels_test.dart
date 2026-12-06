import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/analytics/metric_levels.dart';

void main() {
  zoneLabelTests();
  test('spo2 bands', () {
    expect(spo2Level(100), 'Normal');
    expect(spo2Level(90), 'Normal');
    expect(spo2Level(89), 'Low');
    expect(spo2Level(70), 'Low');
    expect(spo2Level(69), isNull);
    expect(spo2Level(0), isNull);
    expect(spo2Level(101), isNull);
  });

  test('stress levels', () {
    const cases = {
      0: -1,
      1: 1,
      29: 1,
      30: 2,
      59: 2,
      60: 3,
      79: 3,
      80: 4,
      100: 4,
      101: -1,
      -5: -1,
    };
    cases.forEach((s, l) => expect(stressLevel(s), l, reason: '$s'));
    expect(stressLabel(45), 'Normal');
    expect(stressLabel(0), isNull);
  });

  test('stress change', () {
    expect(stressChange(0, 1), -1);
    expect(stressChange(2, 2), 3);
    expect(stressChange(2, 1), 4);
    expect(stressChange(3, 1), 5);
    expect(stressChange(1, 2), 2);
    expect(stressChange(1, 3), 1);
  });

  test('heart rate zones for age 30', () {
    final z = HeartRateZones.forAge(30); // max 190
    expect(
      [z.max, z.fitness, z.warmUp, z.fatBurn, z.aerobic, z.anaerobic],
      [190, 95, 114, 133, 152, 171],
    );
    expect(z.zoneOf(94), -1);
    expect(z.zoneOf(95), 0);
    expect(z.zoneOf(114), 1);
    expect(z.zoneOf(133), 2);
    expect(z.zoneOf(152), 3);
    expect(z.zoneOf(171), 4);
    expect(z.zoneOf(255), -1);
  });

  test('calories', () {
    expect(kcalRun(5, 70), 350);
    expect(kcalWalk(5, 70), 175);
    expect(kcalMet(8, 30, 70), closeTo(294, 1e-9));
  });
}

void zoneLabelTests() {
  test('heart rate zone label', () {
    expect(heartRateZoneLabel(null, 150), isNull);
    expect(heartRateZoneLabel(30, 94), isNull);
    expect(heartRateZoneLabel(30, 95), 'Fitness');
    expect(heartRateZoneLabel(30, 133), 'Fat burn');
    expect(heartRateZoneLabel(30, 171), 'Anaerobic');
  });
}
