import 'dart:async';
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'package:watch_health/backend/models/metric.dart';

/// Local SQLite storage for synced and live readings, sleep sessions and a
/// few app settings, so data survives app restarts.
///
/// Sample writes are queued and written in one batch every few seconds
/// (live heart rate arrives about once per second).
class HealthStore {
  HealthStore({
    DatabaseFactory? factory,
    this.path,
    this.flushEvery = const Duration(seconds: 5),
    this.keepFor = const Duration(days: 90),
  }) : _factory = factory ?? databaseFactory;

  static const _version = 1;

  final DatabaseFactory _factory;

  /// Database file; defaults to `watch_health.db` in the app's database dir.
  final String? path;
  final Duration flushEvery;

  /// Older samples and sleep sessions are deleted on open.
  final Duration keepFor;

  Database? _db;
  final Map<String, (String, int, int)> _pending = {};
  Timer? _flushTimer;

  Database get _d {
    final d = _db;
    if (d == null) throw StateError('HealthStore not opened');
    return d;
  }

  Future<void> open() async {
    final file =
        path ?? p.join(await _factory.getDatabasesPath(), 'watch_health.db');
    _db = await _factory.openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: _version,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE samples (metric TEXT NOT NULL, ts INTEGER NOT NULL, '
            'value INTEGER NOT NULL, PRIMARY KEY (metric, ts))',
          );
          await db.execute(
            'CREATE TABLE sleep (start INTEGER PRIMARY KEY, '
            'end_ts INTEGER NOT NULL, json TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
        },
      ),
    );
    final cutoff = _sec(DateTime.now().subtract(keepFor));
    await _d.delete('samples', where: 'ts < ?', whereArgs: [cutoff]);
    await _d.delete('sleep', where: 'end_ts < ?', whereArgs: [cutoff]);
  }

  Future<void> close() async {
    await flush();
    await _db?.close();
    _db = null;
  }

  static int _sec(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
  static DateTime _time(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000);

  // ---- samples --------------------------------------------------------------

  /// Queues [s] for [metricId]; a later sample with the same time replaces it.
  void putSample(String metricId, Sample s) {
    final ts = _sec(s.time);
    _pending['$metricId@$ts'] = (metricId, ts, s.value);
    _flushTimer ??= Timer(flushEvery, flush);
  }

  /// Writes queued samples now.
  Future<void> flush() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    final d = _db;
    if (d == null || _pending.isEmpty) return;
    final rows = _pending.values.toList();
    _pending.clear();
    final batch = d.batch();
    for (final (m, ts, v) in rows) {
      batch.insert('samples', {
        'metric': m,
        'ts': ts,
        'value': v,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<List<Sample>> loadSamples(String metricId, DateTime since) async {
    await flush();
    final rows = await _d.query(
      'samples',
      columns: ['ts', 'value'],
      where: 'metric = ? AND ts >= ?',
      whereArgs: [metricId, _sec(since)],
      orderBy: 'ts',
    );
    return [
      for (final r in rows) Sample(_time(r['ts'] as int), r['value'] as int),
    ];
  }

  // ---- sleep ----------------------------------------------------------------

  /// Stores a raw `activity_sleep` record (`d`), keyed by its start time.
  Future<void> putSleep(int startSec, int endSec, Object? raw) async {
    await _d.insert('sleep', {
      'start': startSec,
      'end_ts': endSec,
      'json': jsonEncode(raw),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Raw sleep records that ended at or after [since], oldest first.
  Future<List<Object?>> loadSleep(DateTime since) async {
    final rows = await _d.query(
      'sleep',
      columns: ['json'],
      where: 'end_ts >= ?',
      whereArgs: [_sec(since)],
      orderBy: 'start',
    );
    return [for (final r in rows) jsonDecode(r['json'] as String)];
  }

  // ---- key/value ------------------------------------------------------------

  Future<String?> getValue(String key) async {
    final rows = await _d.query(
      'kv',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setValue(String key, String value) => _d.insert('kv', {
    'key': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}
