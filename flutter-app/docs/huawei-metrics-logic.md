# Huawei Health metric logic (heart rate, SpO2, stress, exercise, steps)

Source: `com.huawei.health` 17.0.10.330, decompiled with jadx (class names are obfuscated, so
references give the file and, where useful, the line). Native libraries were inspected by symbol
and disassembly of specific functions. Analysis only; nothing here is implemented in the app yet.

**Main finding:** Huawei Health does very little metric computing on the phone. The watch
computes heart rate, SpO2, stress score, steps, calories, VO2max, recovery time and training
load, and the phone stores and displays them. Phone-side logic is limited to the items below.
Our watch (BOT-WB01) reports its own values over the `tsdb_query` tables, so the same
approach (read the watch's values, add display thresholds) already matches this design.

## 1. Heart rate

Files: `j0/.../fitnessdatatype/HeartRateThresholdConfig.java`, `HeartZoneConf.java`,
`j10/.../HeartRateZoneThreshold.java`.

- Max HR = `220 - age`. Default resting HR = 60. Warning limit default = `220 - age`.
- Posture calibration offsets exist (standing 0, riding 6, strokes/swimming 10, other 5).
- Classify method 0, percent of max HR: `round(max * p / 100.0f)` with p = 50 fitness,
  60 warm-up, 70 fat burn, 80 aerobic, 90 anaerobic.
- Heart-rate-reserve method, `hrr = max - rest`: `round(hrr * p / 100.0f) + rest` with
  p = 59 aerobic base, 74 aerobic advance, 84 lactic acid, 88 anaerobic base, 95 anaerobic advance.
- Lactate threshold (LTHR) method: `lthr = round(rest + (max - rest) * 85 / 100.0f)`, then
  rounded percentages of lthr: 102 anaerobic interval, 97 lactate threshold, 89 aerobic high,
  80 aerobic low, 67 recovery.
- Zone lookup (`HeartZoneConf.whichRateRegion`): bpm >= 255 gives -1 (invalid). Otherwise
  zone 4 if bpm >= top threshold, then 3, 2, 1 for the next thresholds down, zone 0 if
  bpm >= lowest threshold, else -1. Method 0 uses (anaerobic, aerobic, fat burn, warm-up,
  fitness). The other methods use (anaerobic advance, anaerobic base, lactic acid,
  aerobic advance, aerobic base).
- Rope-skipping screen shows a target band of 0.85x to 1.15x.
- Not decoded: how resting HR is derived (it comes from the watch/cloud value), and the
  continuous-HR abnormal alerts (these run on the watch).

## 2. SpO2

- Display bands (`BloodOxygenRangeView.java`): normal is 90 or higher, low is 70 to 89.
- Valid sample check in the track code (`kju.java:579-581`): min and max SpO2 must be in 1..100.
- The measurement itself and the low-oxygen alert run on the watch (capability flags
  `configureCycleBloodOxygenSwitch`, `configureBloodOxygenDownRemind`).
- Not decoded: sleep apnea / breathing-disturbance scoring (`libapnea.so`, `OsaCalScore`).

## 3. Stress

- Level bands (`libStressAdvice.so`, `Condition::GetScoreToStressLvl`, confirmed by the UI
  strings in `PressAutoMonitorActivity.java:96-99`):
  1 to 29 relaxed (level 1), 30 to 59 normal (2), 60 to 79 medium (3), 80 to 99 high (4).
  Score 0 or out of range maps to -1.
- Representative score per level: 20, 40, 70, 90.
- Change between two levels (current a, previous b), `GetPressChangeLvl`: -1 if either
  level is outside 1..4; 3 if a == b; 4 if a == b + 1; 5 if a >= b + 2; 2 if a == b - 1;
  1 if a <= b - 2.
- Not decoded: the score algorithm (`libJanusStressJni.so`: RR-interval cleaning,
  interpolation, FFT, frequency-domain part, NN50, calibration). It needs raw RR intervals
  (HRV), which our watch does not expose. The score has to come from the watch.

## 4. Steps and activity

- Step, calorie and intensity counts are taken from the device records. Calories are stored
  in calories, so the phone divides by 1000 to show kcal (`j11/.../msr.java:414`).
- Three-ring daily goal defaults (`ThreeCircleDataManager.java:302`): steps 10000,
  intensity minutes 25, stand hours 12, calories 270000 cal (270 kcal). Step goal default is
  also 10000 in `SharedPerferenceUtils`.
- Phone step-sensor sanity check (`StandStepCounter.java`): a reading is rejected if it is
  below the previous count or jumps by more than 100000. After more than 3 rejections in a row
  the counter rebases. A rate above 84 steps per 10 s is logged as abnormal.
- Not decoded: `libstep.so` (phone pedometer neural network and peak/valley detection). It
  works on phone accelerometer data, which we do not have from the watch.
- No height-based step-length formula was found in the phone code.

## 5. Exercise and calories

`health/compact/a/CalculateCaloriesUtils.java` (used for manually entered workouts in
`InputSportHistoryActivity.java:113-160`). Distance in km, weight in kg, time in minutes:

| Function | Formula (kcal) | Sport ids |
|---|---|---|
| `a` | 0.5 x km x kg | 257, 275, 281, 282 |
| `b(km, kg)` | 0.75 x km x kg | 260 |
| `d(km, kg)` | 1.0 x km x kg | 258, 264, 280 |
| `e(km, kg)` | 2.6 x km x kg | 262, 266 |
| `e(met, min, kg)` | met x 3.5 x kg x min / 200 | 259, 265 |
| `d`/`b(met, min, kg)` | met x 0.0167 x kg x min | default, 273, 274 |

Negative results are clamped to 0.

- Recovery time, analog recovery time, VO2max and training load are read from device
  extended data (`kjr.java`, `kjk.java`, `nsa.java`). The phone does not compute them.
- Not decoded: `libtrusport_ee.so` (energy expenditure from steps, MET and HR models),
  `libTrackProcessNew.so` (GPS track cleanup).

## What this means for our app

- Implemented in the app (`lib/backend/analytics/metric_levels.dart`, tests in `test/backend/analytics/metric_levels_test.dart`): SpO2 and stress bands shown on the cards; HR zone label on the heart-rate card (age set via the person icon, saved in kv `user_age`); stress change and manual calorie formulas are tested functions with no UI.
- Directly usable: HR zones (section 1), SpO2 bands (2), stress bands and change level (3),
  goal defaults (4), manual calorie formulas (5). These are small and can be ported with
  unit tests.
- Not usable without data our watch does not provide: stress algorithm, phone pedometer.
- Not decoded: apnea score, energy-expenditure model.
- Before porting, the licensing question from the sleep-score work still applies. Formulas
  and thresholds are factual, but copied code is not.
