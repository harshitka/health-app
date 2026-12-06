import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/analytics/exact_math.dart';
import 'package:watch_health/backend/analytics/sleep_score.dart';
import 'package:watch_health/backend/protocol/tsdb.dart';

// The fixture holds expected values produced by running Huawei Health's own
// native sleep-score code (see tools/sleep-score). Dart must reproduce them
// exactly, so these tests compare with equals(), not closeTo().
late final Map<String, dynamic> golden;

List<int> expand(List<dynamic> rle) => [
  for (final p in rle)
    for (var i = 0; i < (p[1] as int); i++) p[0] as int,
];

void main() {
  setUpAll(() {
    golden = jsonDecode(
      File('test/fixtures/sleep_score_golden.json').readAsStringSync(),
    ) as Map<String, dynamic>;
  });

  test('fused multiply-add is exact (matches Python math.fma)', () {
    final cases = golden['fma'] as List;
    expect(cases.length, greaterThan(5000));
    for (final c in cases) {
      final a = (c[0] as num).toDouble();
      final b = (c[1] as num).toDouble();
      final cc = (c[2] as num).toDouble();
      expect(
        fusedMultiplyAdd(a, b, cc),
        (c[3] as num).toDouble(),
        reason: 'fma($a, $b, $cc)',
      );
    }
  });

  test('fused multiply-add handles zeros and cancellation', () {
    expect(fusedMultiplyAdd(0, 5, 3), 3);
    expect(fusedMultiplyAdd(2, 3, 0), 6);
    expect(fusedMultiplyAdd(2, 3, -6), 0);
    expect(fusedMultiplyAdd(-1.5, 2, 0.25), -2.75);
    // where plain a*b+c loses the low bits: (1+2^-30)^2 - 1 - 2^-29
    final a = 1 + 1 / (1 << 30);
    expect(
      fusedMultiplyAdd(a, a, -1 - 1 / (1 << 29)),
      1 / (1 << 30) / (1 << 30),
    );
  });

  test('part scores and final score match the native code', () {
    final cases = golden['fields'] as List;
    expect(cases.length, greaterThan(200));
    for (final c in cases) {
      final s = scoreFromStatistics(
        sleepMinutes: c['total'] as int,
        lightMinutes: c['c3'] as int,
        remMinutes: c['c2'] as int,
        avgLightRunMinutes: (c['seg'] as num).toDouble(),
        snoring: c['snore'] as int,
      )!;
      final p = c['parts'] as Map<String, dynamic>;
      final why = 'case $c';
      expect(s.timeScore, (p['time'] as num).toDouble(), reason: why);
      expect(s.lightScore, (p['light'] as num).toDouble(), reason: why);
      expect(s.runScore, (p['seg'] as num).toDouble(), reason: why);
      expect(s.snoreScore, (p['snore'] as num).toDouble(), reason: why);
      expect(s.remScore, (p['rem'] as num).toDouble(), reason: why);
      expect(s.score, c['score'], reason: why);
    }
  });

  test('whole-night pipeline matches the native code', () {
    final cases = golden['pipeline'] as List;
    expect(cases.length, greaterThan(300));
    for (final c in cases) {
      final epochs = expand(c['epochs'] as List);
      final s = computeSleepScore(epochs, snoring: c['snore'] as int)!;
      final st = c['stats'] as Map<String, dynamic>;
      final p = c['parts'] as Map<String, dynamic>;
      final why = '${c['label']} (${epochs.length} min)';
      expect(s.sleepMinutes, st['total'], reason: why);
      expect(s.lightMinutes, st['c3'], reason: why);
      expect(s.remMinutes, st['c2'], reason: why);
      expect(s.avgLightRunMinutes, (st['seg'] as num).toDouble(), reason: why);
      expect(s.timeScore, (p['time'] as num).toDouble(), reason: why);
      expect(s.lightScore, (p['light'] as num).toDouble(), reason: why);
      expect(s.runScore, (p['seg'] as num).toDouble(), reason: why);
      expect(s.snoreScore, (p['snore'] as num).toDouble(), reason: why);
      expect(s.remScore, (p['rem'] as num).toDouble(), reason: why);
      expect(s.score, c['score'], reason: why);
    }
  });

  test('recorded nights: stage list built from a record, nap handling', () {
    final records = golden['records'] as List;
    expect(records.length, greaterThanOrEqualTo(5));
    var nights = 0;
    for (final r in records) {
      final rec = SleepRecord.parse(r['raw'])!;
      final epochs = epochsFromRecord(rec);
      expect(epochs, expand(r['epochs'] as List));
      final s = scoreSleepRecord(rec);
      if (r['is_nap'] as bool) {
        expect(s, isNull);
      } else {
        nights++;
        expect(s!.score, r['score']);
      }
    }
    expect(nights, greaterThanOrEqualTo(3));
  });

  test('nothing to score', () {
    expect(computeSleepScore([]), isNull);
    expect(computeSleepScore([4, 4, 4]), isNull); // awake only
    expect(
      scoreFromStatistics(
        sleepMinutes: 0,
        lightMinutes: 0,
        remMinutes: 0,
        avgLightRunMinutes: 0,
      ),
      isNull,
    );
  });

  test('hand-checked example', () {
    // 8 h asleep: 48 % light, 22.5 % REM, 30 min average runs, no snoring.
    // time 90+(480-480)... = 90 at 8.0 h, light 100, rem 100, run 100, snore 100
    final s = scoreFromStatistics(
      sleepMinutes: 480,
      lightMinutes: 230, // 47.9 %
      remMinutes: 108, // 22.5 %
      avgLightRunMinutes: 30,
    )!;
    expect(s.timeScore, 90);
    expect(s.runScore, 100);
    expect(s.snoreScore, 100);
    expect(s.remScore, closeTo(100, 1e-9));
    // 0.3*90 + 0.25*~99.8 + 0.15*100 + 0.2*100 + 0.1*100
    expect(s.score, inInclusiveRange(96, 98));
  });
}
