import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bluetooth_classic_serial/flutter_bluetooth_classic.dart';

import '../bluetooth/bt_link.dart';
import '../protocol/app_messages.dart';
import '../protocol/tsdb.dart';
import '../protocol/watch_session.dart';

class Sample {
  Sample(this.time, this.value);
  final DateTime time;
  final int value;
}

/// One measured quantity: live pushes and/or synced history, newest last.
class Metric {
  Metric(
    this.label,
    this.unit, {
    this.table,
    this.extract = _defaultExtract,
    this.sumToday = false,
  });
  final String label;
  final String unit;
  final String? table; // watch tsdb table, if it has synced history
  final Sample? Function(TsdbRecord r) extract;

  /// Show today's total (e.g. steps) instead of the latest sample.
  final bool sumToday;
  final List<Sample> samples = [];
  String? error;

  DateTime? lastSync;

  Sample? get latest => samples.isEmpty ? null : samples.last;

  Iterable<Sample> get today {
    final n = DateTime.now();
    return samples.where(
      (s) =>
          s.time.year == n.year &&
          s.time.month == n.month &&
          s.time.day == n.day,
    );
  }

  int? get displayValue {
    if (!sumToday) return latest?.value;
    final t = today.toList();
    return t.isEmpty ? null : t.fold<int>(0, (a, s) => a + s.value);
  }

  static Sample? _defaultExtract(TsdbRecord r) {
    final v = r.intValue;
    return v == null ? null : Sample(r.time, v);
  }

  void add(Sample s) {
    // Keep ordered by time, one sample per second.
    final sec = s.time.millisecondsSinceEpoch ~/ 1000;
    samples.removeWhere((x) => x.time.millisecondsSinceEpoch ~/ 1000 == sec);
    samples.add(s);
    samples.sort((a, b) => a.time.compareTo(b.time));
    if (samples.length > 2000) samples.removeRange(0, samples.length - 2000);
  }
}

enum LinkState { disconnected, connecting, connected }

/// Connects to the watch, keeps live heart rate on, and pulls the watch's
/// health tables (heart rate, SpO2, stress, steps) every [syncEvery].
class HealthMonitor extends ChangeNotifier {
  HealthMonitor({this.syncEvery = const Duration(minutes: 1)});

  final Duration syncEvery;
  final FlutterBluetoothClassic _bt = FlutterBluetoothClassic();

  final heartRate = Metric('Heart rate', 'bpm', table: TsdbTable.heartRate);
  final spo2 = Metric('SpO2', '%', table: TsdbTable.spo2);
  final stress = Metric('Stress', '', table: TsdbTable.stress);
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

  /// Latest watch battery reading, shown in the status bar.
  BatteryInfo? battery;
  DateTime? batteryAt;

  List<Metric> get metrics => [heartRate, spo2, stress, steps];

  LinkState state = LinkState.disconnected;
  String status = 'Not connected';
  String? firmware;
  bool liveHeartRate = false;
  bool syncing = false;
  final List<String> log = [];

  WatchSession? _session;
  DateTime? _lastLiveAt;
  StreamSubscription<WatchMessage>? _msgSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  Timer? _timer;

  Future<List<BluetoothDevice>> pairedDevices() => _bt.getPairedDevices();

  void _log(String line) {
    log.add('${DateTime.now().toIso8601String().substring(11, 23)}  $line');
    if (log.length > 1000) log.removeRange(0, log.length - 1000);
    notifyListeners();
  }

  void _setStatus(String s, [LinkState? st]) {
    status = s;
    if (st != null) state = st;
    _log('status: $s');
  }

  Future<void> connect(String address) async {
    await _teardown(stopLive: false);
    _lastLiveAt = null;
    _setStatus('Connecting…', LinkState.connecting);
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
          _log('link lost: ${c.status}');
          _teardown(stopLive: false);
          _setStatus('Disconnected (link lost)', LinkState.disconnected);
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
      _setStatus('Connected (service $firmware)', LinkState.connected);

      liveHeartRate = await s.setRealtimeHeart(true);
      _lastLiveAt = DateTime.now(); // grace period before re-enabling
      _log('live heart rate ${liveHeartRate ? 'on' : 'not confirmed'}');

      unawaited(syncNow());
      _timer = Timer.periodic(syncEvery, (_) => syncNow());
    } catch (e) {
      _log('connect error: $e');
      await _teardown(stopLive: false);
      try {
        await _bt.disconnect(); // stop a still-pending plugin connect
      } catch (_) {}
      _setStatus('Not connected: $e', LinkState.disconnected);
    }
  }

  Future<void> disconnect() async {
    await _teardown(stopLive: true);
    _setStatus('Not connected', LinkState.disconnected);
  }

  Future<void> _teardown({required bool stopLive}) async {
    _timer?.cancel();
    _timer = null;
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
  }

  void _onMessage(WatchMessage m) {
    final now = m.watchTime ?? DateTime.now();
    if (m.heartRate case final bpm? when bpm > 0) {
      heartRate.add(Sample(now, bpm));
      _lastLiveAt = DateTime.now();
    } else if (m.stressScore case final score? when score > 0) {
      stress.add(Sample(now, score));
    } else if (m.batteryPercent case final pct?) {
      battery = BatteryInfo(pct, m.chargeState);
      batteryAt = now;
    } else {
      return;
    }
    notifyListeners();
  }

  /// Asks the watch to flush its activity data, then reads today's records
  /// from each health table.
  Future<void> syncNow() async {
    final s = _session;
    if (s == null || syncing) return;
    syncing = true;
    notifyListeners();
    try {
      // The watch sometimes stops (or never starts) the live stream; re-send
      // the stock enable command when no reading arrived for 30 s.
      final last = _lastLiveAt;
      if (last == null ||
          DateTime.now().difference(last) > const Duration(seconds: 30)) {
        liveHeartRate = await s.setRealtimeHeart(true);
        _log('live heart rate re-enabled (${liveHeartRate ? 'ok' : 'no ack'})');
      }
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
            if (sample != null) m.add(sample);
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
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  /// Sleep sessions (night sleep and naps) from the last 36 h, oldest first.
  List<SleepRecord> sleep = [];
  String? sleepError;
  DateTime? sleepSynced;

  /// The most recent night's sleep, if any.
  SleepRecord? get lastNight => sleep.where((r) => !r.isNap).lastOrNull;

  /// Naps that ended after the last night's sleep, or in the last 24 h.
  List<SleepRecord> get recentNaps {
    final since =
        lastNight?.end ?? DateTime.now().subtract(const Duration(hours: 24));
    return sleep.where((r) => r.isNap && r.end.isAfter(since)).toList();
  }

  /// Reads `activity_sleep` for the last 36 h, so a night that started
  /// yesterday evening is included.
  Future<void> _syncSleep(WatchSession s, int toSec) async {
    try {
      final recs = await s.tsdbQuery(
        TsdbTable.sleep,
        fromSec: toSec - 36 * 3600,
        toSec: toSec,
      );
      final parsed = <SleepRecord>[
        for (final r in recs) ?SleepRecord.parse(r.value),
      ]..sort((a, b) => a.start.compareTo(b.start));
      sleep = parsed;
      sleepError = null;
      sleepSynced = DateTime.now();
      _log('activity_sleep: ${recs.length} records, ${parsed.length} parsed');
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
    super.dispose();
  }
}
