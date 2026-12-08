import 'dart:convert';

/// Workout type names. Codes come from the stock app's `SportTypeUtils`;
/// the first group is named by hand, the rest come from its resource names.
const workoutTypeNames = <int, String>{
  1: 'Outdoor run',
  2: 'Outdoor walk',
  3: 'Outdoor cycling',
  4: 'Climbing',
  5: 'Indoor run (treadmill)',
  6: 'Pool swimming',
  7: 'Indoor cycling',
  8: 'Open-water swimming',
  11: 'Trail run',
  12: 'Triathlon',
  13: 'Indoor walk',
  14: 'Hiking',
  15: 'Skiing',
  16: 'Snowboarding',
  17: 'Cross-country skiing',
  20: 'Fitness course',
  21: 'Jump rope',
  22: 'Free diving',
  23: 'Breath-hold training',
  24: 'Breath-hold test',
  25: 'Badminton (score mode)',
  26: 'Badminton (sport mode)',
  128: 'Table tennis',
  129: 'Badminton',
  130: 'Tennis',
  131: 'Football',
  132: 'Basketball',
  133: 'Volleyball',
  134: 'Elliptical machine',
  135: 'Rowing machine',
  136: 'Stepper',
  137: 'Yoga',
  138: 'Pilates',
  139: 'Aerobics',
  140: 'Strength training',
  141: 'Spinning bike',
  142: 'Walking',
  143: 'Hiit',
  144: 'Group training',
  145: 'Cross fit',
  146: 'Functional training',
  147: 'Physical training',
  148: 'Taekwondo',
  149: 'Boxing',
  150: 'Free sparring',
  151: 'Karate',
  152: 'Fencing',
  153: 'Belly dance',
  154: 'Jazz dance',
  155: 'Latin dance',
  156: 'Ballet',
  157: 'Core training',
  158: 'Body combat',
  159: 'Kendo',
  160: 'Single bar',
  161: 'Parallel bars',
  162: 'Street dance',
  163: 'Roller skating',
  164: 'Martial arts',
  165: 'Plaza dancing',
  166: 'Tai chi',
  167: 'Dance',
  168: 'Hula hoop',
  169: 'Frisbee',
  170: 'Darts',
  171: 'Archery',
  172: 'Horse riding',
  173: 'Laser tag',
  174: 'Kite flying',
  175: 'Tug of war',
  176: 'Swinging',
  177: 'Stair climbing',
  178: 'Obstacle race',
  179: 'Pool',
  180: 'Bowling',
  181: 'Shuttlecock',
  182: 'Handball',
  183: 'Baseball',
  184: 'Softball',
  185: 'Cricket',
  186: 'Rugby',
  187: 'Beach football',
  188: 'Beach volleyball',
  189: 'Gateball',
  190: 'Hockey',
  191: 'Squash',
  192: 'Sepak takraw',
  193: 'Dodgeball',
  194: 'Sailing',
  195: 'Surfing',
  196: 'Fishing',
  197: 'Rafting',
  198: 'Dragon boating',
  199: 'Canoeing',
  200: 'Rowing',
  201: 'Water scooter',
  202: 'Sup',
  203: 'Ice skating',
  204: 'Ice hockey',
  205: 'Curling',
  206: 'Bobsleigh',
  207: 'Sledding',
  208: 'Biathlon',
  209: 'Skateboarding',
  210: 'Rock climbing',
  211: 'Bungee jumping',
  212: 'Parkour',
  213: 'Bmx',
  214: 'Orienteering',
  215: 'Parachuting',
  216: 'Motor racing',
  217: 'Fitness',
  218: 'Kettlebell training',
  219: 'Mixed martial arts',
  220: 'Weightlifting',
  221: 'Track and field',
  222: 'Wrestle',
  223: 'Gymnastics',
  224: 'Ballroom dance',
  225: 'Tap dance',
  226: 'Equestrian',
  227: 'Water polo',
  228: 'Polo',
  229: 'Lacrosse',
  230: 'Scooter',
  231: 'Paragliding',
  255: 'Free training',
};

String workoutTypeName(int type) =>
    workoutTypeNames[type] ?? 'Workout (type $type)';

/// Types shown with pace (min/km): runs, walks and hikes.
const paceTypes = {1, 2, 5, 11, 13, 14, 142};

/// One workout summary from the watch table `sports_record`.
///
/// Field names follow the stock `QcRecordSummaryImpl.toQcRecordSummaryImpl`
/// (JSON keys `workoutType`, `startTime`, `endTime`, `sportsTime`, ...).
/// Checked against one real outdoor walk: times are unix seconds, [distance]
/// is metres, pace is seconds per km. [calorie] is assumed to be kcal.
class WorkoutRecord {
  WorkoutRecord({
    required this.id,
    required this.type,
    required this.start,
    required this.end,
    required this.activeSeconds,
    required this.distance,
    required this.calorie,
    required this.steps,
    required this.avgSpeed,
    required this.hrMax,
    required this.hrMin,
    required this.aerobicEffect,
    required this.anaerobicEffect,
    required this.recoveryTime,
    required this.status,
    required this.totalSeconds,
    required this.avgHeart,
    required this.heartZoneSeconds,
    required this.paceZoneSeconds,
    required this.avgPace,
    required this.maxSpeedRaw,
    required this.avgCadence,
    required this.maxCadence,
    required this.avgStepLength,
    required this.raw,
  });

  final int id;

  /// Workout type code (`workoutType`).
  final int type;

  String get typeName => workoutTypeName(type);

  bool get usesPace => paceTypes.contains(type);
  final DateTime start;
  final DateTime end;

  /// `sportsTime`, seconds.
  final int activeSeconds;

  /// `distance`, metres.
  final int distance;

  /// `calorie`, assumed kcal.
  final int calorie;
  final int steps;

  /// Raw `avgSpeed`.
  final int avgSpeed;

  /// `hrABSMaxPeak` and `hrABSMinPeak`, bpm.
  final int hrMax;
  final int hrMin;
  final int aerobicEffect;
  final int anaerobicEffect;
  final int recoveryTime;
  final int status;

  /// `totalTime` including pauses, seconds.
  final int totalSeconds;
  final int avgHeart;

  /// `heartRateZoneTime` and `paceZoneTime`: five values each, as reported.
  final List<int> heartZoneSeconds;
  final List<int> paceZoneSeconds;

  /// `avgPace` in seconds per km (768 = 12:48 /km, checked against the stock
  /// screen). `maxPace` is NOT a pace: for the checked walk it was 75, which
  /// equals the largest graph speed in 0.1 m/s, so it is kept as [maxSpeedRaw].
  final int avgPace;
  final int maxSpeedRaw;

  /// `avgStepFrequency` and `maxStepFrequency`, steps per minute.
  final int avgCadence;
  final int maxCadence;

  /// `avgStepLength`, centimetres (194 = 1.94 m, checked: distance / steps).
  final int avgStepLength;

  /// Every field the watch sent, for display and later decoding.
  final Map<String, Object?> raw;

  /// The stock app's "Workout time": the moving time (`sportsTime`). Falls
  /// back to end minus start if it is missing.
  Duration get duration {
    if (activeSeconds > 0) return Duration(seconds: activeSeconds);
    final d = end.difference(start);
    return d.inSeconds > 0 ? d : Duration.zero;
  }

  /// Average speed in km/h from distance and moving time (4.69 for the
  /// checked walk, as the stock app shows).
  double get avgSpeedKmh =>
      activeSeconds > 0 ? distance / activeSeconds * 3.6 : 0;

  static DateTime _t(int s) =>
      DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true).toLocal();

  /// Parses one `d` value (a map or a JSON string). Returns null if it is
  /// not a workout summary.
  static WorkoutRecord? parse(Object? d) {
    Object? v = d;
    if (v is String) {
      try {
        v = jsonDecode(v);
      } catch (_) {
        return null;
      }
    }
    if (v is! Map) return null;
    final m = {for (final e in v.entries) '${e.key}': e.value};
    int n(String k) {
      final x = m[k];
      return x is num ? x.toInt() : 0;
    }

    List<int> list(String k) {
      final x = m[k];
      return x is List
          ? [for (final e in x) e is num ? e.toInt() : 0]
          : const [];
    }

    final startSec = n('startTime');
    if (startSec <= 0) return null;
    final endSec = n('endTime');
    return WorkoutRecord(
      id: n('recordId'),
      type: n('workoutType'),
      start: _t(startSec),
      end: _t(endSec > 0 ? endSec : startSec),
      activeSeconds: n('sportsTime'),
      distance: n('distance'),
      calorie: n('calorie'),
      steps: n('step'),
      avgSpeed: n('avgSpeed'),
      hrMax: n('hrABSMaxPeak'),
      hrMin: n('hrABSMinPeak'),
      aerobicEffect: n('aerobicSportsEffects'),
      anaerobicEffect: n('anaerobicSportsEffect'),
      recoveryTime: n('recoveryTime'),
      status: n('status'),
      totalSeconds: n('totalTime'),
      avgHeart: n('avgHeart'),
      heartZoneSeconds: list('heartRateZoneTime'),
      paceZoneSeconds: list('paceZoneTime'),
      avgPace: n('avgPace'),
      maxSpeedRaw: n('maxPace'),
      avgCadence: n('avgStepFrequency'),
      maxCadence: n('maxStepFrequency'),
      avgStepLength: n('avgStepLength'),
      raw: m,
    );
  }
}

/// One kilometre of a workout, from the `sports_pace` table.
class WorkoutSplit {
  WorkoutSplit({
    required this.index,
    required this.seconds,
    required this.partial,
  });

  /// 1-based kilometre number.
  final int index;

  /// Time spent in this kilometre. A full km's time is also its pace.
  final int seconds;

  /// True for the last, shorter piece ("Less than 1 km").
  final bool partial;
}

/// Splits from raw `sports_pace` values (`{index, pace, distanceTail, unit}`).
/// A record with a `distanceTail` is the last, partial piece: its time is the
/// workout's moving time minus the full kilometres. Checked against the stock
/// app's screen for one walk (20'16", 11'19", 25'57", 3'23", 3'22", 2'47",
/// then "less than 1 km, 19'28"").
List<WorkoutSplit> buildSplits(List<Object?> raw, int movingSeconds) {
  final recs = <Map>[];
  for (var v in raw) {
    if (v is String) {
      try {
        v = jsonDecode(v);
      } catch (_) {
        continue;
      }
    }
    if (v is Map && v['index'] is num && v['pace'] is num) recs.add(v);
  }
  recs.sort((a, b) => (a['index'] as num).compareTo(b['index'] as num));
  final out = <WorkoutSplit>[];
  var full = 0;
  for (final r in recs) {
    final tail = r['distanceTail'] is num
        ? (r['distanceTail'] as num).toInt()
        : 0;
    final idx = (r['index'] as num).toInt();
    if (tail > 0) {
      final rest = movingSeconds - full;
      out.add(
        WorkoutSplit(index: idx, seconds: rest > 0 ? rest : 0, partial: true),
      );
    } else {
      final sec = (r['pace'] as num).toInt();
      full += sec;
      out.add(WorkoutSplit(index: idx, seconds: sec, partial: false));
    }
  }
  return out;
}

/// Fastest full kilometre in [splits] (seconds), or 0 if there is none.
int fastestSplit(List<WorkoutSplit> splits) {
  final full = [
    for (final s in splits)
      if (!s.partial && s.seconds > 0) s.seconds,
  ];
  return full.isEmpty ? 0 : full.reduce((a, b) => a < b ? a : b);
}

/// The `sports_graph` series of one workout: one `[speed, cadence, heartRate]`
/// record per sample, spread evenly over the moving time (about 5 s apart).
/// Speed is in 0.1 m/s (checked: the largest value, 75, gives the 2'13" fastest
/// pace the stock app shows; cadence and heart rate match the summary maxima).
class WorkoutGraph {
  WorkoutGraph(this.speed, this.cadence, this.heartRate, this.stepSeconds);

  /// 0.1 m/s per sample; 0 means standing still.
  final List<int> speed;
  final List<int> cadence;
  final List<int> heartRate;

  /// Seconds between samples.
  final double stepSeconds;

  int get length => heartRate.length;

  static WorkoutGraph? parse(List<Object?> raw, int movingSeconds) {
    final sp = <int>[], cad = <int>[], hr = <int>[];
    for (final v in raw) {
      if (v is List && v.length >= 3 && v.every((e) => e is num)) {
        sp.add((v[0] as num).toInt());
        cad.add((v[1] as num).toInt());
        hr.add((v[2] as num).toInt());
      }
    }
    if (hr.isEmpty) return null;
    return WorkoutGraph(
      sp,
      cad,
      hr,
      movingSeconds > 0 ? movingSeconds / hr.length : 5,
    );
  }

  /// Pace in seconds per km at sample [i], or 0 when standing still.
  int paceAt(int i) => speed[i] > 0 ? (10000 / speed[i]).round() : 0;

  /// Fastest pace in seconds per km over the whole workout (0 if none).
  int get fastestPace {
    final m = speed.isEmpty ? 0 : speed.reduce((a, b) => a > b ? a : b);
    return m > 0 ? (10000 / m).round() : 0;
  }

  DateTime timeAt(DateTime start, int i) =>
      start.add(Duration(milliseconds: (i * stepSeconds * 1000).round()));
}

/// "12:48" for a pace in seconds per km, or "--" when unknown.
String formatPace(int secPerKm) {
  if (secPerKm <= 0) return '--';
  return '${secPerKm ~/ 60}:${(secPerKm % 60).toString().padLeft(2, '0')}';
}
