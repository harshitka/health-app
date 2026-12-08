import 'package:flutter_bluetooth_classic_serial/flutter_bluetooth_classic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:watch_health/backend/services/health_monitor.dart';
import 'package:watch_health/backend/data/health_store.dart';

void main() {
  workoutPartTests();
  workoutStoreTests();
  sqfliteFfiInit();

  Future<HealthStore> openStore([String path = inMemoryDatabasePath]) async {
    final s = HealthStore(factory: databaseFactoryFfi, path: path);
    await s.open();
    return s;
  }

  test('samples survive close and reopen, later value wins', () async {
    final dir = await databaseFactoryFfi.getDatabasesPath();
    final path =
        '$dir/health_store_test_${DateTime.now().microsecondsSinceEpoch}.db';
    final t = DateTime.now().subtract(const Duration(hours: 1));
    var s = await openStore(path);
    s.putSample('activity_spo2', Sample(t, 97));
    s.putSample('activity_spo2', Sample(t, 98)); // same time replaces
    s.putSample('activity_heartRate', Sample(t, 70));
    await s.close();

    s = await openStore(path);
    final spo2 = await s.loadSamples(
      'activity_spo2',
      t.subtract(const Duration(minutes: 1)),
    );
    expect(spo2.map((x) => x.value), [98]);
    expect(
      spo2.single.time.millisecondsSinceEpoch ~/ 1000,
      t.millisecondsSinceEpoch ~/ 1000,
    );
    expect((await s.loadSamples('activity_heartRate', t)).single.value, 70);
    await s.close();
    await databaseFactoryFfi.deleteDatabase(path);
  });

  test('old samples are pruned on open', () async {
    final dir = await databaseFactoryFfi.getDatabasesPath();
    final path =
        '$dir/health_store_prune_${DateTime.now().microsecondsSinceEpoch}.db';
    var s = await openStore(path);
    final old = DateTime.now().subtract(const Duration(days: 200));
    s.putSample('m', Sample(old, 1));
    s.putSample('m', Sample(DateTime.now(), 2));
    await s.close();
    s = await openStore(path);
    expect((await s.loadSamples('m', DateTime(2000))).map((x) => x.value), [2]);
    await s.close();
    await databaseFactoryFfi.deleteDatabase(path);
  });

  test('sleep records and key/value round trip', () async {
    final s = await openStore();
    final raw = {
      'type': 0,
      'enter_sleep_stamp': 1796084940,
      'exit_sleep_stamp': 1796095920,
      'times': 183,
      'states': [
        {'timestamp': 1796085000, 'value': 2},
      ],
    };
    await s.putSleep(1796084940, 1796095920, raw);
    await s.putSleep(1796084940, 1796095920, raw); // same start replaces
    final back = await s.loadSleep(
      DateTime.fromMillisecondsSinceEpoch(1796000000 * 1000),
    );
    expect(back, [raw]);
    expect(await s.getValue('last_device'), isNull);
    await s.setValue('last_device', 'AA:BB');
    await s.setValue('last_device', 'CC:DD');
    expect(await s.getValue('last_device'), 'CC:DD');
    await s.close();
  });

  test('metric buckets merge live samples; addAll matches add', () {
    final m = Metric('HR', 'bpm', bucketSeconds: 15);
    final base = DateTime.fromMillisecondsSinceEpoch(1796076000 * 1000);
    m.add(Sample(base, 60));
    final stored = m.add(Sample(base.add(const Duration(seconds: 9)), 64));
    expect(m.samples.length, 1); // same 15 s slot
    expect(stored.time, base);
    expect(m.latest!.value, 64);
    m.add(Sample(base.add(const Duration(seconds: 16)), 70));
    expect(m.samples.length, 2);

    final n = Metric('HR', 'bpm', bucketSeconds: 15)
      ..addAll([
        Sample(base.add(const Duration(seconds: 16)), 70),
        Sample(base, 60),
        Sample(base.add(const Duration(seconds: 9)), 64),
      ]);
    expect(n.samples.map((s) => s.value), [64, 70]);
  });

  test('pickWatch prefers the last device, then an HONOR CHOICE name', () {
    final a = BluetoothDevice(name: 'Earbuds', address: 'AA', paired: true);
    final w1 = BluetoothDevice(
      name: 'HONOR CHOICE Watch-FFD',
      address: 'W1',
      paired: true,
    );
    final w2 = BluetoothDevice(name: 'Other', address: 'W2', paired: true);
    expect(HealthMonitor.pickWatchFrom([a, w1, w2], 'W2'), w2);
    expect(HealthMonitor.pickWatchFrom([a, w1, w2], 'gone'), w1);
    expect(HealthMonitor.pickWatchFrom([a], null), isNull);
  });
}

void workoutStoreTests() {
  sqfliteFfiInit();

  test('workouts are saved, replaced by start time, and reloaded', () async {
    final s = HealthStore(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    await s.open();
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await s.putWorkout(now - 3600, now - 1800, {'workoutType': 1});
    await s.putWorkout(now - 3600, now - 1800, {'workoutType': 2});
    final got = await s.loadWorkouts(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    expect(got, [
      {'workoutType': 2},
    ]);
    await s.close();
  });

  test('a version 1 database gains the workouts table', () async {
    final dir = await databaseFactoryFfi.getDatabasesPath();
    final path =
        '$dir/health_store_v1_${DateTime.now().microsecondsSinceEpoch}.db';
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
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
    await old.close();
    final s = HealthStore(factory: databaseFactoryFfi, path: path);
    await s.open();
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await s.putWorkout(now - 10, now, {'a': 1});
    expect(
      await s.loadWorkouts(DateTime.now().subtract(const Duration(hours: 1))),
      hasLength(1),
    );
    await s.close();
    await databaseFactoryFfi.deleteDatabase(path);
  });
}

void workoutPartTests() {
  sqfliteFfiInit();
  test('workout parts are stored per workout and part', () async {
    final s = HealthStore(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    await s.open();
    final t = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 100;
    expect(await s.loadWorkoutPart(t, 'pace'), isNull);
    await s.putWorkoutPart(t, 'pace', [
      {'index': 1},
    ]);
    await s.putWorkoutPart(t, 'done', const []);
    expect(await s.loadWorkoutPart(t, 'pace'), [
      {'index': 1},
    ]);
    expect(await s.loadWorkoutPart(t, 'done'), isEmpty);
    expect(await s.loadWorkoutPart(t + 1, 'pace'), isNull);
    await s.close();
  });
}
