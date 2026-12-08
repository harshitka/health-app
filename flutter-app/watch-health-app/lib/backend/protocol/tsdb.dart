import 'dart:convert';
import 'dart:typed_data';

import 'package:watch_health/backend/protocol/ubjson.dart';

/// Watch time-series tables under `/data/share/system/` (`QcTsdbUtil.DB_*`).
class TsdbTable {
  static const heartRate = 'activity_heartRate';
  static const spo2 = 'activity_spo2';
  static const stress = 'activity_stress';
  static const step = 'activity_step';
  static const calorie = 'activity_calorie';
  static const distance = 'activity_distance';
  static const sleep = 'activity_sleep';
  static const duration = 'activity_duration';
  static const motion = 'activity_motion';
  static const status = 'activity_status';

  // Workout tables (`QcTsdbUtil.DB_SPORTS_*` in the stock app). Only
  // [sportsRecord] is read so far.
  static const sportsRecord = 'sports_record';
  static const sportsSpo2 = 'sports_spo2';
  static const sportsPace = 'sports_pace';
  static const sportsGraph = 'sports_graph';
  static const sportsSectionRun = 'sports_section_run';
  static const sportsSectionSwim = 'sports_section_swim';

  static String path(String table) => '/data/share/system/$table';
}

/// One record: `{"ts": unix seconds, "d": value}`.
class TsdbRecord {
  TsdbRecord(this.ts, this.value);
  final int ts;
  final Object? value;

  DateTime get time =>
      DateTime.fromMillisecondsSinceEpoch(ts * 1000, isUtc: true).toLocal();

  /// Best-effort numeric value. Some tables (e.g. stress) store objects or
  /// JSON strings rather than plain numbers.
  int? get intValue => numericValue(value);

  static const _preferredKeys = [
    'score',
    'value',
    'step',
    'steps',
    'heart',
    'spo2',
    'd',
  ];

  static int? numericValue(Object? v, [int depth = 0]) {
    if (depth > 3) return null;
    if (v is num) return v.toInt();
    if (v is String) {
      final s = v.trim();
      final n = num.tryParse(s);
      if (n != null) return n.toInt();
      if (s.startsWith('{') || s.startsWith('[')) {
        try {
          return numericValue(jsonDecode(s), depth + 1);
        } catch (_) {}
      }
      return null;
    }
    if (v is Map) {
      for (final k in _preferredKeys) {
        if (v.containsKey(k)) {
          final n = numericValue(v[k], depth + 1);
          if (n != null) return n;
        }
      }
      for (final x in v.values) {
        if (x is num) return x.toInt();
      }
      return null;
    }
    if (v is List) {
      for (final x in v) {
        final n = numericValue(x, depth + 1);
        if (n != null) return n;
      }
    }
    return null;
  }

  @override
  String toString() => 'TsdbRecord($ts, $value)';
}

/// An `activity_motion` record: per-minute arrays starting one minute before
/// `sT` (`sL` steps, `cL` calories, `dL` distance), as read by the stock
/// `QcFitnessComponentImpl`.
class MotionRecord {
  MotionRecord(this.start, this.stepsPerMinute, this.calories, this.distance);
  final DateTime start;
  final List<int> stepsPerMinute;
  final List<int> calories;
  final List<int> distance;

  int get steps => stepsPerMinute.fold(0, (a, b) => a + b);

  static MotionRecord? parse(Object? d) {
    Object? v = d;
    if (v is String) {
      try {
        v = jsonDecode(v);
      } catch (_) {
        return null;
      }
    }
    if (v is! Map || v['sT'] is! num) return null;
    List<int> ints(Object? x) {
      if (x is String) {
        try {
          x = jsonDecode(x);
        } catch (_) {
          return const [];
        }
      }
      return x is List
          ? [for (final e in x) e is num ? e.toInt() : 0]
          : const [];
    }

    final startSec = (((v['sT'] as num).toInt() - 60) ~/ 60) * 60;
    return MotionRecord(
      DateTime.fromMillisecondsSinceEpoch(
        startSec * 1000,
        isUtc: true,
      ).toLocal(),
      ints(v['sL']),
      ints(v['cL']),
      ints(v['dL']),
    );
  }
}

enum SleepStage { awake, rem, light, deep, unknown }

/// One stage segment of a sleep session.
class SleepSegment {
  SleepSegment(this.stage, this.start, this.end);
  final SleepStage stage;
  final DateTime start;
  final DateTime end;
  Duration get duration => end.difference(start);
}

/// An `activity_sleep` record (parsed like the stock `SleepData`).
/// `type` 0 is a night's sleep, 1 a nap. State codes, checked against the
/// stock sample and real data: 0 awake, 1 REM (`eye_move`), 2 light, 3 deep.
class SleepRecord {
  SleepRecord({
    required this.isNap,
    required this.start,
    required this.end,
    required this.awakeMin,
    required this.lightMin,
    required this.deepMin,
    required this.remMin,
    required this.totalMin,
    required this.segments,
  });

  final bool isNap;
  final DateTime start;
  final DateTime end;
  final int awakeMin;
  final int lightMin;
  final int deepMin;
  final int remMin;
  final int totalMin; // `times`
  final List<SleepSegment> segments;

  static DateTime _t(int s) =>
      DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true).toLocal();

  static SleepStage _stage(int v) => switch (v) {
    0 => SleepStage.awake,
    1 => SleepStage.rem,
    2 => SleepStage.light,
    3 => SleepStage.deep,
    _ => SleepStage.unknown,
  };

  static SleepRecord? parse(Object? d) {
    Object? v = d;
    if (v is String) {
      try {
        v = jsonDecode(v);
      } catch (_) {
        return null;
      }
    }
    if (v is! Map) return null;
    int i(String k) => (v as Map)[k] is num ? (v[k] as num).toInt() : 0;
    final enter = i('enter_sleep_stamp');
    final exit = i('exit_sleep_stamp');
    if (enter <= 0 || exit <= enter) return null;
    final states = <(int, int)>[];
    final raw = v['states'];
    if (raw is List) {
      for (final s in raw) {
        if (s is Map && s['timestamp'] is num && s['value'] is num) {
          states.add((
            (s['timestamp'] as num).toInt(),
            (s['value'] as num).toInt(),
          ));
        }
      }
    }
    final segs = <SleepSegment>[];
    for (var k = 0; k < states.length; k++) {
      final a = k == 0 ? enter : states[k].$1;
      final b = k == states.length - 1 ? exit : states[k + 1].$1;
      if (b > a) segs.add(SleepSegment(_stage(states[k].$2), _t(a), _t(b)));
    }
    return SleepRecord(
      isNap: i('type') != 0,
      start: _t(enter),
      end: _t(exit),
      awakeMin: i('awake'),
      lightMin: i('light_sleep'),
      deepMin: i('deep_sleep'),
      remMin: i('eye_move'),
      totalMin: i('times'),
      segments: segs,
    );
  }
}

/// One page of a `tsdb_query` reply.
class TsdbPage {
  TsdbPage({
    required this.result,
    required this.bufIsFull,
    required this.count,
    required this.records,
  });

  final int result;
  final bool bufIsFull;
  final int count;
  final List<TsdbRecord> records;

  static TsdbPage parse(List<int> raw) {
    final m = ubjsonDecode(raw);
    if (m is! Map) throw FormatException('tsdb_query reply is not a map');
    final recs = <TsdbRecord>[];
    final list = m['records'];
    if (list is List) {
      for (final r in list) {
        if (r is Map && r['ts'] is num) {
          recs.add(TsdbRecord((r['ts'] as num).toInt(), r['d']));
        }
      }
    }
    return TsdbPage(
      result: (m['result'] as num?)?.toInt() ?? -1,
      bufIsFull: m['buf_is_full'] == true,
      count: (m['count'] as num?)?.toInt() ?? recs.length,
      records: recs,
    );
  }
}

/// `tsdb_query` input, with the keys and order `Tsdb.query` +
/// `ExecService.execPyLpc` produce in the stock app.
Uint8List buildTsdbQuery({
  required String table,
  required int fromSec,
  required int toSec,
  required int index,
  required int count,
  required String eventId,
}) => ubjsonEncode({
  'path': TsdbTable.path(table),
  'from': fromSec,
  'to': toSec,
  'index': index,
  'count': count,
  '_eventId': eventId,
  '_module': 'tsdb_query',
});
