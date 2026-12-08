import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_bluetooth_classic_serial/flutter_bluetooth_classic.dart';

import 'package:watch_health/backend/bluetooth/bt_link.dart';
import 'package:watch_health/backend/protocol/app_messages.dart';
import 'package:watch_health/backend/protocol/tsdb.dart';
import 'package:watch_health/backend/protocol/watch_session.dart';
import 'package:watch_health/backend/protocol/workout.dart';
import 'package:watch_health/backend/data/health_store.dart';
import 'package:watch_health/backend/models/metric.dart';
import 'package:watch_health/backend/analytics/metric_levels.dart';
import 'package:watch_health/backend/analytics/series.dart';
import 'package:watch_health/backend/analytics/sleep_score.dart';

export 'package:watch_health/backend/models/metric.dart';

enum LinkState { disconnected, connecting, connected }

/// Connects to the watch, keeps live heart rate on, pulls the watch's health
/// tables every [syncEvery], and keeps everything in a local [HealthStore].
class HealthMonitor extends ChangeNotifier {
  HealthMonitor({
    this.syncEvery = const Duration(minutes: 5),
    this.liveCheckEvery = const Duration(seconds: 30),
    this.connectAttempts = 3,
    this.retryDelay = const Duration(seconds: 3),
    HealthStore? store,
  }) : _store = store ?? HealthStore();

  final Duration syncEvery;

  /// How often to check that live heart rate is still arriving.
  final Duration liveCheckEvery;
  final int connectAttempts;
  final Duration retryDelay;

  final HealthStore _store;
  late final FlutterBluetoothClassic _bt = FlutterBluetoothClassic();

  // Live heart rate arrives about once per second; keep one value per 15 s.
  late final heartRate = Metric(
    'Heart rate',
    'bpm',
    table: TsdbTable.heartRate,
    bucketSeconds: 15,
    levelOf: (bpm) => heartRateZoneLabel(userAge, bpm),
  );
  final spo2 = Metric('SpO2', '%', table: TsdbTable.spo2, levelOf: spo2Level);
  final stress = Metric(
    'Stress',
    '',
    table: TsdbTable.stress,
    levelOf: stressLabel,
  );
  // This firmware has no activity_step table; steps live in activity_motion
  // as per-minute arrays, which the stock app sums.
  final steps = Metric(
    'Steps today',
    '',
    table: TsdbTable.motion,
    sumToday: true,
    extract: (r) {
      final m = MotionRecord.parse(r.value);
      return m == null ? null : Sample(m.start, m.steps);
    },
  );

  List<Metric> get metrics => [heartRate, spo2, stress, steps];

  /// Latest watch battery reading, shown in the status bar.
  BatteryInfo? battery;
  DateTime? batteryAt;

  /// Sleep sessions (night sleep and naps) from the last 36 h, oldest first.
  List<SleepRecord> sleep = [];

  /// Workouts saved on the phone (last 90 days), newest last.
  List<WorkoutRecord> workouts = [];
  String? workoutsError;
  DateTime? workoutsSynced;
  bool workoutsSyncing = false;
  String? sleepError;
  DateTime? sleepSynced;

  LinkState state = LinkState.disconnected;
  String status = 'Not connected';

  /// Set when connecting failed; the UI shows it as an error.
  String? connectError;
  String? firmware;
  bool liveHeartRate = false;
  bool syncing = false;
  DateTime? lastSyncAt;

  /// Address of the last successfully connected watch.
  String? lastDevice;
  final List<String> log = [];

  bool _initialized = false;
  bool _connecting = false;

  /// True after the user taps Disconnect; stops automatic reconnects.
  bool _userDisconnected = false;
  WatchSession? _session;
  DateTime? _lastLiveAt;
  StreamSubscription<WatchMessage>? _msgSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  Timer? _syncTimer;
  Timer? _liveTimer;

  static const _kLastDevice = 'last_device';
  static const _kBattery = 'battery';
  static const _kLiveHr = 'live_hr_enabled';
  static const _kAge = 'user_age';

  /// User age (years) for heart-rate zones. Null until the user sets it.
  int? userAge;

  /// Saves the age (5..120) and refreshes the zone label.
  Future<void> setUserAge(int? age) async {
    if (age != null && (age < 5 || age > 120)) return;
    userAge = age;
    notifyListeners();
    unawaited(_store.setValue(_kAge, age?.toString() ?? '').catchError((_) {}));
  }

  /// User setting: keep live heart rate streaming while connected. Saved.
  bool liveHrEnabled = true;

  Future<List<BluetoothDevice>> pairedDevices() => _bt.getPairedDevices();

  // ---- storage --------------------------------------------------------------

  /// Opens local storage and loads saved data. Safe to call more than once.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await _store.open();
      final since = DateTime.now().subtract(const Duration(days: 2));
      for (final m in metrics) {
        m.addAll(await _store.loadSamples(m.id, since));
      }
      await _loadSleep();
      await _loadWorkouts();
      lastDevice = await _store.getValue(_kLastDevice);
      liveHrEnabled = await _store.getValue(_kLiveHr) != 'false';
      userAge = int.tryParse(await _store.getValue(_kAge) ?? '');
      final b = await _store.getValue(_kBattery);
      if (b != null) {
        final j = jsonDecode(b) as Map<String, Object?>;
        battery = BatteryInfo(
          (j['percent'] as num).toInt(),
          (j['chargeState'] as num?)?.toInt(),
        );
        batteryAt = DateTime.fromMillisecondsSinceEpoch(
          (j['at'] as num).toInt(),
        );
      }
      _log('storage loaded');
    } catch (e) {
      _log('storage error: $e');
    }
    notifyListeners();
  }

  /// Writes queued samples to storage (call when the app goes to background).
  Future<void> flush() async {
    try {
      await _store.flush();
    } catch (e) {
      _log('storage flush error: $e');
    }
  }

  void _record(Metric m, Sample s) {
    final stored = m.add(s);
    try {
      _store.putSample(m.id, stored);
    } catch (_) {} // storage not open: keep data in memory only
  }

  Future<void> _loadWorkouts() async {
    final since = DateTime.now().subtract(const Duration(days: 90));
    workouts = [
      for (final raw in await _store.loadWorkouts(since))
        ?WorkoutRecord.parse(raw),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  /// Reads workouts as part of the normal sync. First the `sports_record`
  /// summaries (`days` back), then, once per new workout, its per-km splits
  /// (`sports_section_run`), pace list (`sports_pace`) and graph data
  /// (`sports_graph`) for the workout's own time window, as the stock app does.
  /// All are read-only `tsdb_query` calls.
  Future<void> _syncWorkouts(WatchSession s, int toSec, {int days = 30}) async {
    workoutsSyncing = true;
    workoutsError = null;
    notifyListeners();
    try {
      final recs = await s.tsdbQuery(
        TsdbTable.sportsRecord,
        fromSec: toSec - days * 86400,
        toSec: toSec,
      );
      final fresh = <WorkoutRecord>[];
      for (final r in recs) {
        final w = WorkoutRecord.parse(r.value);
        if (w == null) continue;
        fresh.add(w);
        try {
          await _store.putWorkout(
            w.start.millisecondsSinceEpoch ~/ 1000,
            w.end.millisecondsSinceEpoch ~/ 1000,
            r.value,
          );
        } catch (_) {}
      }
      _log('sports_record: ${recs.length} records, ${fresh.length} parsed');
      for (final w in fresh) {
        if (_session != s) break;
        await _syncWorkoutParts(s, w);
      }
      try {
        await _loadWorkouts();
      } catch (_) {
        workouts = fresh..sort((a, b) => a.start.compareTo(b.start));
      }
      workoutsSynced = DateTime.now();
    } catch (e) {
      workoutsError = '$e';
      _log('sports_record: $e');
    } finally {
      workoutsSyncing = false;
      notifyListeners();
    }
  }

  static const _parts = {
    'section_run': TsdbTable.sportsSectionRun,
    'pace': TsdbTable.sportsPace,
    'graph': TsdbTable.sportsGraph,
  };

  Future<void> _syncWorkoutParts(WatchSession s, WorkoutRecord w) async {
    final startSec = w.start.millisecondsSinceEpoch ~/ 1000;
    final endSec = w.end.millisecondsSinceEpoch ~/ 1000;
    try {
      if (await _store.loadWorkoutPart(startSec, 'done') != null) return;
    } catch (_) {
      return; // storage not open: skip details
    }
    var ok = true;
    for (final e in _parts.entries) {
      try {
        final recs = await s.tsdbQuery(
          e.value,
          fromSec: startSec,
          toSec: endSec,
        );
        await _store.putWorkoutPart(startSec, e.key, [
          for (final r in recs) r.value,
        ]);
        _log(
          '${e.value}: ${recs.length} records'
          '${recs.isEmpty ? '' : ', first ${recs.first.value}'}',
        );
      } catch (err) {
        ok = false;
        _log('${e.value}: $err');
      }
    }
    // Mark complete only if every part was read, so a failed read is retried.
    if (ok) await _store.putWorkoutPart(startSec, 'done', const []);
  }

  Future<List<Object?>> _part(WorkoutRecord w, String part) async {
    try {
      return await _store.loadWorkoutPart(
            w.start.millisecondsSinceEpoch ~/ 1000,
            part,
          ) ??
          const [];
    } catch (_) {
      return const [];
    }
  }

  /// Per-km splits of [w], from the saved `sports_pace` records.
  Future<List<WorkoutSplit>> splitsOf(WorkoutRecord w) async =>
      buildSplits(await _part(w, 'pace'), w.activeSeconds);

  /// Heart-rate, cadence and speed curves of [w], from `sports_graph`.
  Future<WorkoutGraph?> graphOf(WorkoutRecord w) async =>
      WorkoutGraph.parse(await _part(w, 'graph'), w.activeSeconds);

  Future<void> _loadSleep() async {
    final since = DateTime.now().subtract(const Duration(hours: 36));
    sleep = [
      for (final raw in await _store.loadSleep(since)) ?SleepRecord.parse(raw),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  // ---- logging and status ---------------------------------------------------

  void _log(String line) {
    final stamped =
        '${DateTime.now().toIso8601String().substring(11, 23)}  $line';
    log.add(stamped);
    // Mirror to the Android system log (tag "flutter", prefix "WH") so it
    // can be read with `adb logcat`; raw frame bytes are left out.
    if (!line.startsWith('TX ') && !line.startsWith('RX')) {
      debugPrint('WH $stamped');
    }
    if (log.length > 1000) log.removeRange(0, log.length - 1000);
    notifyListeners();
  }

  void _setStatus(String s, [LinkState? st]) {
    status = s;
    if (st != null) state = st;
    _log('status: $s');
  }

  // ---- connection -----------------------------------------------------------

  /// Picks the watch to connect to at startup: the last connected one if it
  /// is still paired, otherwise the first paired "HONOR CHOICE" device.
  BluetoothDevice? pickWatch(List<BluetoothDevice> paired) =>
      pickWatchFrom(paired, lastDevice);

  static BluetoothDevice? pickWatchFrom(
    List<BluetoothDevice> paired,
    String? lastDevice,
  ) =>
      paired.where((d) => d.address == lastDevice).firstOrNull ??
      paired
          .where((d) => d.name.toUpperCase().contains('HONOR CHOICE'))
          .firstOrNull;

  /// Connects, retrying up to [connectAttempts] times. Returns true on success.
  Future<bool> connectWithRetry(String address) async {
    if (_connecting) return false;
    _connecting = true;
    _userDisconnected = false;
    connectError = null;
    String? lastErr;
    try {
      for (var attempt = 1; attempt <= connectAttempts; attempt++) {
        if (attempt > 1) await Future<void>.delayed(retryDelay);
        if (_userDisconnected) return false;
        final label = connectAttempts > 1
            ? 'Connecting (attempt $attempt of $connectAttempts)…'
            : 'Connecting…';
        lastErr = await _connectOnce(address, label);
        if (lastErr == null) return true;
      }
    } finally {
      _connecting = false;
    }
    connectError =
        'Could not connect after $connectAttempts attempts: $lastErr';
    _setStatus(connectError!, LinkState.disconnected);
    return false;
  }

  /// After the link drops on its own, reconnect with the same retry limit.
  void _reconnectSoon(String address) {
    if (_userDisconnected || _connecting) return;
    Future<void>.delayed(retryDelay, () {
      if (_userDisconnected || _connecting) return;
      if (state != LinkState.disconnected) return;
      _log('reconnecting after link loss');
      connectWithRetry(address);
    });
  }

  /// One connection attempt. Returns null on success, else the error text.
  Future<String?> _connectOnce(String address, String label) async {
    await _teardown(stopLive: false);
    _lastLiveAt = null;
    _setStatus(label, LinkState.connecting);
    try {
      // The plugin's connect() returns as soon as it *starts* connecting; the
      // socket is ready only after a CONNECTED event.
      final opened = Completer<void>();
      _connSub = _bt.onConnectionChanged.listen((c) {
        _log('bt: ${c.status}');
        if (!opened.isCompleted) {
          c.isConnected
              ? opened.complete()
              : opened.completeError(StateError(c.status));
          return;
        }
        if (!c.isConnected && state != LinkState.disconnected) {
          final wasConnected = state == LinkState.connected;
          _log('link lost: ${c.status}');
          _teardown(stopLive: false);
          _setStatus('Disconnected (link lost)', LinkState.disconnected);
          // A drop during the handshake is handled by the retry loop.
          if (wasConnected) _reconnectSoon(address);
        }
      });
      if (!await _bt.connect(address)) {
        throw StateError('connect failed. Is Honor Health holding the watch?');
      }
      await opened.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => throw TimeoutException(
          'no connection after 15 s. Is Honor Health holding the watch?',
        ),
      );
      // The plugin reports CONNECTED just before it sets up its output stream.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final s = WatchSession(BtLink(_bt, address), log: _log);
      _session = s;
      _msgSub = s.messages.listen(_onMessage);

      _setStatus('Handshake…');
      await s.linkUp();
      final info = await s.deviceInfo();
      firmware = info['udbd.ver'];
      connectError = null;
      _setStatus('Connected (service $firmware)', LinkState.connected);
      lastDevice = address;
      unawaited(_store.setValue(_kLastDevice, address).catchError((_) {}));

      if (liveHrEnabled) await _startLive(s);

      unawaited(syncNow(reason: 'connect'));
      _syncTimer = Timer.periodic(syncEvery, (_) => syncNow(reason: 'timer'));
      return null;
    } catch (e) {
      _log('connect error: $e');
      await _teardown(stopLive: false);
      try {
        await _bt.disconnect(); // stop a still-pending plugin connect
      } catch (_) {}
      _setStatus('Not connected: $e', LinkState.disconnected);
      return '$e';
    }
  }

  Future<void> disconnect() async {
    _userDisconnected = true;
    await _teardown(stopLive: true);
    _setStatus('Not connected', LinkState.disconnected);
  }

  Future<void> _teardown({required bool stopLive}) async {
    _syncTimer?.cancel();
    _syncTimer = null;
    _liveTimer?.cancel();
    _liveTimer = null;
    final s = _session;
    if (stopLive && liveHeartRate && s != null) {
      try {
        await s.setRealtimeHeart(false); // don't leave the sensor running
      } catch (_) {}
    }
    liveHeartRate = false;
    await _msgSub?.cancel();
    _msgSub = null;
    await _connSub?.cancel();
    _connSub = null;
    _session = null;
    await s?.dispose();
    if (s != null) {
      try {
        await _bt.disconnect();
      } catch (_) {}
    }
    unawaited(flush());
  }

  // ---- live data ------------------------------------------------------------

  void _onMessage(WatchMessage m) {
    final now = m.watchTime ?? DateTime.now();
    if (m.heartRate case final bpm? when bpm > 0) {
      _record(heartRate, Sample(now, bpm));
      _lastLiveAt = DateTime.now();
    } else if (m.stressScore case final score? when score > 0) {
      _record(stress, Sample(now, score));
    } else if (m.batteryPercent case final pct?) {
      battery = BatteryInfo(pct, m.chargeState);
      batteryAt = now;
      unawaited(
        _store
            .setValue(
              _kBattery,
              jsonEncode({
                'percent': pct,
                'chargeState': m.chargeState,
                'at': now.millisecondsSinceEpoch,
              }),
            )
            .catchError((_) {}),
      );
    } else {
      return;
    }
    notifyListeners();
  }

  Future<void> _startLive(WatchSession s) async {
    try {
      liveHeartRate = await s.setRealtimeHeart(true);
      _log('live heart rate ${liveHeartRate ? 'on' : 'not confirmed'}');
    } catch (e) {
      _log('live heart rate start failed: $e');
    }
    _lastLiveAt = DateTime.now(); // grace period before re-enabling
    _liveTimer?.cancel();
    _liveTimer = Timer.periodic(liveCheckEvery, (_) => _checkLive());
  }

  Future<void> _stopLive(WatchSession s) async {
    _liveTimer?.cancel();
    _liveTimer = null;
    try {
      await s.setRealtimeHeart(false);
      _log('live heart rate off');
    } catch (e) {
      _log('live heart rate stop failed: $e');
    }
    liveHeartRate = false;
  }

  /// Turns live heart rate on or off, saves the choice, and applies it now if
  /// connected. Off stops the stream and the 30 s keep-alive check.
  Future<void> setLiveHrEnabled(bool on) async {
    liveHrEnabled = on;
    notifyListeners();
    unawaited(
      _store.setValue(_kLiveHr, on ? 'true' : 'false').catchError((_) {}),
    );
    final s = _session;
    if (s == null || state != LinkState.connected) return;
    on ? await _startLive(s) : await _stopLive(s);
    notifyListeners();
  }

  /// The watch sometimes stops (or never starts) the live stream; re-send the
  /// stock enable command when no reading arrived for [liveCheckEvery].
  Future<void> _checkLive() async {
    final s = _session;
    if (s == null || !liveHrEnabled) return;
    final last = _lastLiveAt;
    if (last != null && DateTime.now().difference(last) <= liveCheckEvery) {
      return;
    }
    try {
      liveHeartRate = await s.setRealtimeHeart(true);
      _lastLiveAt = DateTime.now(); // wait a full period before trying again
      _log('live heart rate re-enabled (${liveHeartRate ? 'ok' : 'no ack'})');
    } catch (e) {
      _log('live heart rate re-enable failed: $e');
    }
    notifyListeners();
  }

  // ---- periodic sync ----------------------------------------------------------

  /// Asks the watch to flush its activity data, reads its battery, then reads
  /// today's records from each health table and the last 36 h of sleep.
  Future<void> syncNow({String reason = 'manual'}) async {
    final s = _session;
    if (s == null || syncing) return;
    syncing = true;
    _log('sync start ($reason)');
    notifyListeners();
    try {
      final ack = await s.requestAppMessage(
        appActiveRecord,
        intentActivateDataRequest,
        {},
        timeout: const Duration(seconds: 8),
      );
      _log('sync notice ${ack == null ? 'not answered' : 'answered'}');

      // The reply also arrives on the message stream, where _onMessage
      // records it; this only logs the outcome.
      final bat = await s.getBattery();
      _log(
        'battery: ${bat == null ? 'no reply' : '${bat.percent}% ${bat.stateLabel}'}',
      );

      final now = DateTime.now();
      final from =
          DateTime(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 1000;
      final to = now.millisecondsSinceEpoch ~/ 1000;
      for (final m in metrics.where((m) => m.table != null)) {
        if (_session != s) return; // disconnected meanwhile
        try {
          final recs = await s.tsdbQuery(m.table!, fromSec: from, toSec: to);
          for (final r in recs) {
            final sample = m.extract(r);
            if (sample != null) _record(m, sample);
          }
          m.error = null;
          m.lastSync = DateTime.now();
          _log('${m.table}: ${recs.length} records${_lastRaw(recs)}');
        } catch (e) {
          m.error = '$e';
          _log('${m.table}: $e');
        }
        notifyListeners();
      }
      if (_session == s) await _syncSleep(s, to);
      if (_session == s) {
        await _syncWorkouts(s, to, days: workoutsSynced == null ? 30 : 3);
      }
      lastSyncAt = DateTime.now();
      await flush();
      _log('sync done ($reason)');
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  /// Saved samples of [m] from the last [days] days (this day included).
  /// Falls back to the in-memory samples if storage is not open.
  Future<List<Sample>> history(Metric m, int days) async {
    final now = DateTime.now();
    final since = DateTime(now.year, now.month, now.day - (days - 1));
    try {
      return await _store.loadSamples(m.id, since);
    } catch (_) {
      return m.samples.where((x) => !x.time.isBefore(since)).toList();
    }
  }

  /// Chart-ready history of [m] for [range]. "Today" uses the live in-memory
  /// samples, which are newer than storage.
  Future<MetricSeries> loadSeries(Metric m, HistoryRange range) async {
    final data = range == HistoryRange.today
        ? m.today.toList()
        : await history(m, range.days);
    return MetricSeries.from(data, range, cumulative: m.sumToday);
  }

  /// Saved night sleeps (naps left out) from the last [days] days, with
  /// scores, oldest first.
  Future<List<(SleepRecord, SleepScore?)>> sleepHistory(int days) async {
    try {
      final raw = await _store.loadSleep(
        DateTime.now().subtract(Duration(days: days)),
      );
      final recs =
          [for (final r in raw) ?SleepRecord.parse(r)]
              .where((r) => !r.isNap)
              .toList()
            ..sort((a, b) => a.start.compareTo(b.start));
      return [for (final r in recs) (r, scoreSleepRecord(r))];
    } catch (_) {
      return [
        for (final r in sleep.where((r) => !r.isNap)) (r, scoreSleepRecord(r)),
      ];
    }
  }

  /// The most recent night's sleep, if any.
  SleepRecord? get lastNight => sleep.where((r) => !r.isNap).lastOrNull;

  final Map<String, SleepScore?> _scoreCache = {};

  /// Sleep score for [lastNight] (Huawei's method), or null.
  SleepScore? get lastNightScore {
    final n = lastNight;
    if (n == null) return null;
    final key =
        '${n.start.millisecondsSinceEpoch}-${n.end.millisecondsSinceEpoch}'
        '-${n.segments.length}';
    return _scoreCache.putIfAbsent(key, () => scoreSleepRecord(n));
  }

  /// Naps that ended after the last night's sleep, or in the last 24 h.
  List<SleepRecord> get recentNaps {
    final since =
        lastNight?.end ?? DateTime.now().subtract(const Duration(hours: 24));
    return sleep.where((r) => r.isNap && r.end.isAfter(since)).toList();
  }

  /// Reads `activity_sleep` for the last 36 h, so a night that started
  /// yesterday evening is included, and stores each session.
  Future<void> _syncSleep(WatchSession s, int toSec) async {
    try {
      final recs = await s.tsdbQuery(
        TsdbTable.sleep,
        fromSec: toSec - 36 * 3600,
        toSec: toSec,
      );
      var parsed = 0;
      for (final r in recs) {
        final rec = SleepRecord.parse(r.value);
        if (rec == null) continue;
        parsed++;
        try {
          await _store.putSleep(
            rec.start.millisecondsSinceEpoch ~/ 1000,
            rec.end.millisecondsSinceEpoch ~/ 1000,
            r.value,
          );
        } catch (_) {}
      }
      try {
        await _loadSleep();
      } catch (_) {
        sleep = [for (final r in recs) ?SleepRecord.parse(r.value)]
          ..sort((a, b) => a.start.compareTo(b.start));
      }
      sleepError = null;
      sleepSynced = DateTime.now();
      _log('activity_sleep: ${recs.length} records, $parsed parsed');
    } catch (e) {
      sleepError = '$e';
      _log('activity_sleep: $e');
    }
    notifyListeners();
  }

  static String _lastRaw(List<TsdbRecord> recs) {
    if (recs.isEmpty) return '';
    final r = recs.last;
    var raw = '${r.value}';
    if (raw.length > 160) raw = '${raw.substring(0, 160)}…';
    return ', last ts=${r.ts} d=$raw';
  }

  @override
  void dispose() {
    _teardown(stopLive: true);
    unawaited(_store.close().catchError((_) {}));
    super.dispose();
  }
}
