import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/protocol/workout.dart';

// Captured from the HONOR CHOICE watch: one outdoor walk (sports_record).
const walk = {
  'recordId': 10017,
  'workoutType': 2,
  'status': 1,
  'startTime': 1796702161,
  'endTime': 1796707426,
  'totalTime': 5265,
  'temperature': 0,
  'weather': 0,
  'recoveryTime': 0,
  'hrABSMinPeak': 67,
  'hrABSMaxPeak': 131,
  'avgHeart': 83,
  'heartRateZoneTime': [460, 180, 0, 0, 0],
  'detailsCount': [0, 7, 0, 0, 1038],
  'anaerobicSportsEffect': 0,
  'aerobicSportsEffects': 0,
  'sportsTime': 5192,
  'activeTime': 5192,
  'calorie': 155,
  'distance': 6764,
  'step': 3487,
  'targetPercent': 0,
  'targetPercentType': 0,
  'avgPace': 768,
  'maxPace': 75,
  'avgStepFrequency': 40,
  'maxStepFrequency': 134,
  'avgStepLength': 194,
  'paceZoneTime': [25, 50, 20, 55, 785],
  'graphId': [0, 3, 4],
};

void main() {
  test('parses the real outdoor walk, as a map and as a JSON string', () {
    for (final w in [
      WorkoutRecord.parse(walk)!,
      WorkoutRecord.parse(jsonEncode(walk))!,
    ]) {
      expect(w.id, 10017);
      expect(w.type, 2);
      expect(w.typeName, 'Outdoor walk');
      expect(w.usesPace, isTrue);
      expect(
        w.duration,
        const Duration(seconds: 5192),
      ); // stock "Workout time" 01:26:32
      expect(w.activeSeconds, 5192);
      expect(w.totalSeconds, 5265);
      expect([w.distance, w.calorie, w.steps], [6764, 155, 3487]);
      expect([w.hrMax, w.hrMin, w.avgHeart], [131, 67, 83]);
      expect([w.avgPace, w.maxSpeedRaw], [768, 75]);
      expect([w.avgCadence, w.maxCadence, w.avgStepLength], [40, 134, 194]);
      expect(w.heartZoneSeconds, [460, 180, 0, 0, 0]);
      expect(w.paceZoneSeconds, [25, 50, 20, 55, 785]);
    }
  });

  test('the walk numbers agree with each other', () {
    final w = WorkoutRecord.parse(walk)!;
    // pace (s/km) matches distance and moving time
    expect(
      (w.activeSeconds / (w.distance / 1000)).round(),
      closeTo(w.avgPace, 2),
    );
    // step length (cm) matches distance / steps
    expect((w.distance / w.steps * 100).round(), closeTo(w.avgStepLength, 1));
  });

  test('pace formatting', () {
    expect(formatPace(768), '12:48');
    expect(formatPace(75), '1:15');
    expect(formatPace(0), '--');
  });

  test('type names', () {
    expect(workoutTypeName(1), 'Outdoor run');
    expect(workoutTypeName(3), 'Outdoor cycling');
    expect(workoutTypeName(137), 'Yoga');
    expect(workoutTypeName(9999), 'Workout (type 9999)');
  });

  test('duration falls back to active time without an end time', () {
    final w = WorkoutRecord.parse({
      'startTime': 1700000000,
      'sportsTime': 600,
    })!;
    expect(w.duration, const Duration(seconds: 600));
  });

  test('rejects values that are not workouts', () {
    expect(WorkoutRecord.parse(null), isNull);
    expect(WorkoutRecord.parse(72), isNull);
    expect(WorkoutRecord.parse('not json'), isNull);
    expect(WorkoutRecord.parse({'workoutType': 1}), isNull);
  });

  test('average speed matches the stock screen (4.69 km/h)', () {
    expect(WorkoutRecord.parse(walk)!.avgSpeedKmh.toStringAsFixed(2), '4.69');
  });

  // Real sports_pace records of the same walk.
  const pace = [
    {'distanceTail': 0, 'pace': 1216, 'index': 1, 'unit': 0},
    {'distanceTail': 0, 'pace': 679, 'index': 2, 'unit': 0},
    {'distanceTail': 0, 'pace': 1557, 'index': 3, 'unit': 0},
    {'distanceTail': 0, 'pace': 203, 'index': 4, 'unit': 0},
    {'distanceTail': 0, 'pace': 202, 'index': 5, 'unit': 0},
    {'distanceTail': 0, 'pace': 167, 'index': 6, 'unit': 0},
    {'distanceTail': 7600, 'pace': 2, 'index': 7, 'unit': 0},
  ];

  test('splits reproduce the stock "Split details"', () {
    final s = buildSplits(pace, 5192);
    String m(int x) => '${x ~/ 60}\'${(x % 60).toString().padLeft(2, '0')}"';
    expect(s.take(6).map((x) => m(x.seconds)), [
      '20\'16"',
      '11\'19"',
      '25\'57"',
      '3\'23"',
      '3\'22"',
      '2\'47"',
    ]);
    expect(s.last.partial, isTrue);
    expect(m(s.last.seconds), '19\'28"'); // "Less than 1 km. Time spent 19'28""
    expect(fastestSplit(s), 167); // "Fastest pace (/km) 2'47""
    // five full km add up to the stock "Split time 01:04:17"
    expect(s.take(5).fold<int>(0, (a, x) => a + x.seconds), 3857);
  });

  test('splits ignore bad values', () {
    expect(
      buildSplits(const [
        null,
        5,
        'x',
        {'index': 1},
      ], 100),
      isEmpty,
    );
  });

  test('graph: [speed 0.1 m/s, cadence, heart rate]', () {
    // First real records, then one fast sample (75 = the walk\'s maximum).
    final g = WorkoutGraph.parse(const [
      [0, 0, 84],
      [0, 0, 81],
      [75, 134, 120],
      [20, 90, 100],
    ], 20)!;
    expect(g.length, 4);
    expect(g.heartRate, [84, 81, 120, 100]);
    expect(g.cadence.last, 90);
    expect(g.stepSeconds, 5);
    expect(g.fastestPace, 133); // stock "Fastest pace (Real time) 2\'13""
    expect(g.paceAt(0), 0); // standing still
    expect(g.paceAt(3), 500);
    expect(WorkoutGraph.parse(const [], 10), isNull);
    expect(
      WorkoutGraph.parse(const [
        [1, 2],
      ], 10),
      isNull,
    );
  });
}
