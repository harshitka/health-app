# Sleep score (Huawei Health method)

The app's sleep score is Huawei Health's score for **tracked** sleep, ported to
Dart in `watch-health-app/lib/backend/analytics/sleep_score.dart`. It was recovered from
`libDetailSleepJni.so` in Huawei Health 17.0.10.330 (`SleepStatistics::
CalculatedSleepScore` and its five part functions) and checked against that
code by running it in an emulator (see `tools/sleep-score`).

It is Huawei's method applied to this watch's sleep stages. It will not always
equal the number Huawei Health shows. Huawei's algorithm is proprietary; check
licensing before distributing the app.

## Formula

```
score = round( 0.30 * time + 0.25 * light + 0.15 * runs + 0.20 * snoring + 0.10 * rem )
```

Rounding is `trunc(sum + 0.5)`. Each part is a piecewise-linear scale from 20 to
100, flat outside its end points. Nothing adjusts the score afterwards
(`OneSleepResult::Adjust` is empty).

| Part | Input | Points (input -> score) |
|---|---|---|
| time | hours asleep (minutes / 60), awake excluded | 0-4 -> 20, 4.8 -> 40, 5.6 -> 60, 6.4 -> 70, 7.2 -> 80, 8 -> 90, 8.4 -> 100, 8.6 -> 90, 8.8 -> 80, 9.5 -> 70, 10 -> 60; flat 60 beyond 10 h |
| light | light minutes / minutes asleep x 100 | 0-5 -> 20, 10 -> 40, 15 -> 60, 20 -> 70, 30 -> 80, 40 -> 90, 48 -> 100, 50 -> 90, 52 -> 80, 55 -> 70, 60 -> 60, 70 -> 40, flat after |
| rem | REM minutes / minutes asleep x 100 | 0 -> 40, 5 -> 60, 10 -> 70, 15 -> 80, 20 -> 90, 22.5 -> 100, 25 -> 90, 27.5 -> 80, 30 -> 70, 32.5 -> 60, 35 -> 40, 40 -> 20, flat after |
| runs | average length (min) of unbroken light-sleep runs of 4+ min | 0-4 -> 20, 6 -> 40, 10 -> 60, 15 -> 70, 20 -> 80, 25 -> 90, 30 -> 100, flat after |
| snoring | snoring count from the watch (0 = none) | 0 -> 100, 5 -> 90, 10 -> 80, 20 -> 70, 25 -> 60, 30 -> 40, flat after |

Interpolation is `y0 + ((x - x0) * (y1 - y0)) / (x1 - x0)`. The weighted sum
uses fused multiply-add (ARM64 `fmadd`), as does the running average of the run
length, so `lib/backend/analytics/exact_math.dart` implements an exact fused multiply-add.
Plain arithmetic gave a different score in about 0.2% of 3 million random
combinations of part scores on a quarter-point grid.

## Inputs from the stage list

`SleepStatistics::StatusStatistics` takes one status code per minute:

| Code | Meaning | Evidence |
|---|---|---|
| 1 | deep | by elimination (counted in time only) |
| 2 | REM | the REM part divides the count of this code by sleep time |
| 3 | light | its share is scored with a peak at 48% |
| 4 | awake | left out of sleep time |

Sleep time is the count of codes 1, 2 and 3. The run length is the running
average of runs of code 3 that last at least 4 minutes; a run still going at the
end of the night is not counted. This watch's stages map as: deep 1, REM 2,
light 3, awake 4. Unknown codes behave like the previous minute.

Snoring: this watch reports none, so the app uses 0, which scores 100.

## How it was checked

- 34,000 cases compared with the native code: every minute count 1-1500, every
  light/REM count at several night lengths, exact breakpoints and +/- epsilon,
  4,000 run lengths, random nights from Markov chains and awkward stage lists
  (runs of 3-6 minutes, unknown codes, all-awake). 0 mismatches.
- Deliberately wrong versions of the port (weight, breakpoint, rounding, no
  fused arithmetic) are caught by the comparison.
- The Dart tests (`test/backend/analytics/sleep_score_test.dart`) reproduce 329 whole nights,
  288 boundary cases, 9 recorded sessions and 6,000 fused multiply-adds exactly
  from `test/fixtures/sleep_score_golden.json`. Deliberately broken Dart code
  fails them.

## Not covered

- Two stage clean-up steps that Huawei runs before scoring
  (`OneSleepResult::ModifySleepStatusByContinue` and `...ByTimeSeg`) are not
  decoded, so Huawei's own score for the same night can differ a little.
- The mapping of code 3 to light and code 1 to deep is inferred (see above).
- The cut-offs for "not ideal / fine / good / excellent" are not decoded; the
  app shows only the number.
- Naps: the native code handles them separately. The app does not score them.
- The older manual-entry formula (`hna.a/d/e` in the Java code) is a different,
  simpler score and is not used.
