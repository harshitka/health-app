/// Display thresholds taken from Huawei Health 17.0.10.330
/// (see docs/huawei-metrics-logic.md). Pure functions, no I/O.
library;

/// SpO2 band: 90 and above is normal, 70 to 89 is low. Other values
/// (outside 1..100, or below 70) have no band.
String? spo2Level(int v) {
  if (v < 1 || v > 100) return null;
  if (v >= 90) return 'Normal';
  if (v >= 70) return 'Low';
  return null;
}

/// Stress level 1..4 from a score, or -1 when the score is not 1..100.
/// Mirrors libStressAdvice.so `GetScoreToStressLvl`.
int stressLevel(int score) {
  if (score >= 1 && score <= 29) return 1;
  if (score >= 30 && score <= 59) return 2;
  if (score >= 60 && score <= 79) return 3;
  if (score >= 80 && score <= 100) return 4;
  return -1;
}

const _stressNames = {1: 'Relaxed', 2: 'Normal', 3: 'Medium', 4: 'High'};

String? stressLabel(int score) => _stressNames[stressLevel(score)];

/// Change between two stress levels, `GetPressChangeLvl`:
/// -1 invalid, 1 down 2+, 2 down 1, 3 same, 4 up 1, 5 up 2+.
int stressChange(int current, int previous) {
  if (current < 1 || current > 4 || previous < 1 || previous > 4) return -1;
  if (current == previous) return 3;
  if (current == previous + 1) return 4;
  if (current >= previous + 2) return 5;
  if (current == previous - 1) return 2;
  return 1;
}

/// Heart-rate zones (percent of max HR method, classify method 0).
class HeartRateZones {
  HeartRateZones._(
    this.max,
    this.fitness,
    this.warmUp,
    this.fatBurn,
    this.aerobic,
    this.anaerobic,
  );

  /// Huawei: max = 220 - age.
  factory HeartRateZones.forAge(int age) {
    final max = 220 - age;
    int p(int pct) => _roundHalfUp(max * pct / 100.0);
    return HeartRateZones._(max, p(50), p(60), p(70), p(80), p(90));
  }

  final int max, fitness, warmUp, fatBurn, aerobic, anaerobic;

  /// 0 fitness, 1 warm-up, 2 fat burn, 3 aerobic, 4 anaerobic, -1 none.
  /// bpm of 255 or more is invalid.
  int zoneOf(int bpm) {
    if (bpm >= 255) return -1;
    if (bpm >= anaerobic) return 4;
    if (bpm >= aerobic) return 3;
    if (bpm >= fatBurn) return 2;
    if (bpm >= warmUp) return 1;
    if (bpm >= fitness) return 0;
    return -1;
  }
}

// Java Math.round for non-negative values.
int _roundHalfUp(double x) => (x + 0.5).floor();

/// Manual-workout calories (kcal), `CalculateCaloriesUtils`.
double kcalMet(double met, double minutes, double kg) =>
    met * 3.5 * kg * minutes / 200;
double kcalRun(double km, double kg) => km * kg;
double kcalWalk(double km, double kg) => km * kg * 0.5;

const _zoneNames = ['Fitness', 'Warm-up', 'Fat burn', 'Aerobic', 'Anaerobic'];

/// Zone name for [bpm] at [age], or null if the age is unset or bpm is below
/// the lowest zone.
String? heartRateZoneLabel(int? age, int bpm) {
  if (age == null) return null;
  final z = HeartRateZones.forAge(age).zoneOf(bpm);
  return z < 0 ? null : _zoneNames[z];
}

/// One heart-rate zone: its name and the bpm range it covers.
class HeartRateBand {
  const HeartRateBand(this.name, this.fromBpm, this.toBpm);
  final String name;
  final int fromBpm;

  /// Highest bpm in the zone (the next zone's start minus one); the last
  /// zone ends at max HR.
  final int toBpm;
}

extension HeartRateZoneBands on HeartRateZones {
  /// The five zones in order, for drawing a zone scale.
  List<HeartRateBand> get bands {
    final starts = [fitness, warmUp, fatBurn, aerobic, anaerobic];
    return [
      for (var i = 0; i < 5; i++)
        HeartRateBand(
          _zoneNames[i],
          starts[i],
          i < 4 ? starts[i + 1] - 1 : max,
        ),
    ];
  }
}
