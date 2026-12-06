import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/protocol/tsdb.dart';

// Night sleep as read from the real watch (activity_sleep, decoded UBJSON).
final realNight = <String, Object?>{
  'type': 0,
  'awake': 0,
  'light_sleep': 107,
  'deep_sleep': 54,
  'eye_move': 22,
  'enter_sleep_stamp': 1796084940,
  'exit_sleep_stamp': 1796095920,
  'times': 183,
  'states': [
    for (final s in [
      [1796085000, 2],
      [1796085660, 3],
      [1796087400, 2],
      [1796087940, 3],
      [1796088660, 2],
      [1796090640, 1],
      [1796091960, 2],
      [1796093520, 3],
      [1796094300, 2],
    ])
      {'timestamp': s[0], 'value': s[1]},
  ],
};

int minutesOf(SleepRecord r, SleepStage st) => r.segments
    .where((s) => s.stage == st)
    .fold(0, (a, s) => a + s.duration.inMinutes);

void main() {
  test('real night: stage codes reproduce the watch totals', () {
    final r = SleepRecord.parse(realNight)!;
    expect(r.isNap, isFalse);
    expect(r.totalMin, 183);
    expect(minutesOf(r, SleepStage.light), 107);
    expect(minutesOf(r, SleepStage.deep), 54);
    expect(minutesOf(r, SleepStage.rem), 22);
    expect(minutesOf(r, SleepStage.awake), 0);
    expect(r.segments.first.start, r.start); // first segment starts at enter
    expect(r.segments.last.end, r.end); // last segment ends at exit
  });

  test('stock SleepData sample: awake=0, rem=1, light=2, deep=3', () {
    // Totals from the sample embedded in com.hihonor.sciSleep.SleepData.
    final states = [
      [1695991860, 2],
      [1695992100, 3],
      [1695993120, 2],
      [1695993420, 3],
      [1695994320, 2],
      [1695996660, 1],
      [1695997260, 2],
      [1695999000, 3],
      [1696000080, 2],
      [1696002180, 1],
      [1696002660, 2],
      [1696003260, 3],
      [1696004100, 2],
      [1696005780, 1],
      [1696006500, 2],
      [1696006860, 3],
      [1696007760, 2],
      [1696010700, 1],
      [1696011420, 2],
      [1696014900, 1],
      [1696015740, 2],
      [1696016160, 3],
      [1696017060, 2],
      [1696019580, 1],
      [1696020300, 3],
      [1696021440, 2],
      [1696021980, 1],
      [1696023360, 0],
      [1696023660, 2],
      [1696023840, 3],
      [1696024200, 2],
      [1696024320, 1],
      [1696024800, 0],
      [1696024860, 2],
      [1696025700, 2],
      [1696026660, 3],
      [1696027200, 2],
    ];
    final r = SleepRecord.parse({
      'type': 0,
      'awake': 6,
      'light_sleep': 374,
      'deep_sleep': 128,
      'eye_move': 99,
      'enter_sleep_stamp': 1695991800,
      'exit_sleep_stamp': 1696028220,
      'times': 607,
      'states': [
        for (final s in states) {'timestamp': s[0], 'value': s[1]},
      ],
    })!;
    expect(minutesOf(r, SleepStage.awake), 6);
    expect(minutesOf(r, SleepStage.rem), 99);
    expect(minutesOf(r, SleepStage.deep), 128);
    expect(minutesOf(r, SleepStage.light), 374);
  });

  test('nap and bad records', () {
    final nap = SleepRecord.parse(
      '{"type":1,"light_sleep":26,"enter_sleep_stamp":1796036640,'
      '"exit_sleep_stamp":1796038200,"times":26,'
      '"states":[{"timestamp":1796036700,"value":2}]}',
    )!;
    expect(nap.isNap, isTrue);
    expect(nap.totalMin, 26);
    expect(SleepRecord.parse({'type': 0}), isNull);
    expect(SleepRecord.parse('not json'), isNull);
    expect(SleepRecord.parse(42), isNull);
  });
}
