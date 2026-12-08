import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_classic_serial/flutter_bluetooth_classic.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:watch_health/backend/services/health_monitor.dart';
import 'package:watch_health/ui/pages/log_page.dart';
import 'package:watch_health/ui/pages/metric_detail_page.dart';
import 'package:watch_health/ui/theme/metric_style.dart';
import 'package:watch_health/ui/pages/sleep_detail_page.dart';
import 'package:watch_health/ui/pages/workouts_page.dart';
import 'package:watch_health/ui/theme/theme.dart';
import 'package:watch_health/ui/widgets/battery_indicator.dart';
import 'package:watch_health/ui/widgets/charts.dart';
import 'package:watch_health/ui/widgets/fx.dart';
import 'package:watch_health/ui/widgets/pulse_orb.dart';
import 'package:watch_health/ui/widgets/stage_timeline.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage>
    with WidgetsBindingObserver {
  final _monitor = HealthMonitor();
  List<BluetoothDevice> _devices = [];
  BluetoothDevice? _selected;
  String? _setupError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _monitor.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Save queued readings before Android may stop the app.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _monitor.flush();
    }
  }

  /// Loads saved data, then connects to the watch automatically.
  Future<void> _start() async {
    await _monitor.init();
    final watch = await _loadDevices();
    if (!mounted) return;
    if (watch == null) {
      setState(() => _setupError ??= 'No paired HONOR CHOICE watch found');
      return;
    }
    await _monitor.connectWithRetry(watch.address);
  }

  /// Fills the device list and returns the watch to auto-connect to.
  Future<BluetoothDevice?> _loadDevices() async {
    final st = await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ].request();
    if (st.values.any((s) => !s.isGranted)) {
      if (mounted) setState(() => _setupError = 'Bluetooth permission denied');
      return null;
    }
    final list = await _monitor.pairedDevices();
    final watch = _monitor.pickWatch(list);
    if (!mounted) return null;
    setState(() {
      _setupError = null;
      _devices = list;
      _selected = watch ?? list.firstOrNull;
    });
    return watch;
  }

  /// Pull-to-refresh starts a watch sync. Its progress shows in the spinner
  /// next to the Sync button.
  Future<void> _pullToSync(HealthMonitor m) {
    if (m.state != LinkState.connected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Connect to the watch to sync')),
      );
      return Future<void>.value();
    }
    unawaited(m.syncNow(reason: 'swipe'));
    return Future<void>.value();
  }

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _monitor,
      builder: (context, _) {
        final m = _monitor;
        final connected = m.state == LinkState.connected;
        final idle = m.state == LinkState.disconnected;
        final error = idle ? (_setupError ?? m.connectError) : null;
        return Scaffold(
          body: AuroraBackground(
            child: SafeArea(
              child: RefreshIndicator(
                color: Neon.cyan,
                backgroundColor: Neon.surface,
                onRefresh: () => _pullToSync(m),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    _header(m, connected, idle, error),
                    const SizedBox(height: 12),
                    FadeSlideIn(child: _hero(m)),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FadeSlideIn(
                            delay: const Duration(milliseconds: 120),
                            child: _tile(m, m.spo2),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: FadeSlideIn(
                            delay: const Duration(milliseconds: 200),
                            child: _tile(m, m.stress),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 280),
                      child: _stepsTile(m),
                    ),
                    const SizedBox(height: 14),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 360),
                      child: _sleepTile(m),
                    ),
                    const SizedBox(height: 14),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 440),
                      child: _workoutsTile(m),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ---- header ---------------------------------------------------------------

  Widget _header(HealthMonitor m, bool connected, bool idle, String? error) {
    final color = error != null
        ? Neon.pink
        : connected
        ? Neon.green
        : m.state == LinkState.connecting
        ? Neon.amber
        : Neon.textDim;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'WATCH HEALTH',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w300,
                  letterSpacing: 5,
                ),
              ),
            ),
            if (connected && m.battery != null)
              BatteryIndicator(battery: m.battery!, at: m.batteryAt),
            IconButton(
              tooltip: 'Protocol log',
              icon: const Icon(Icons.terminal_rounded, size: 20),
              onPressed: () => _open(LogPage(monitor: m)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        GlassCard(
          radius: 18,
          glow: color,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  boxShadow: [BoxShadow(color: color, blurRadius: 10)],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Text(
                    error ?? m.status,
                    key: ValueKey(error ?? m.status),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: error != null ? Neon.pink : Colors.white70,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              if (connected)
                m.syncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : IconButton(
                        tooltip: 'Sync now',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.sync_rounded, size: 20),
                        onPressed: m.syncNow,
                      )
              else if (idle)
                TextButton(
                  onPressed: _selected == null
                      ? null
                      : () => m.connectWithRetry(_selected!.address),
                  child: Text(m.connectError == null ? 'Connect' : 'Retry'),
                ),
              IconButton(
                tooltip: 'Watch',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.watch_rounded, size: 20),
                onPressed: () => _deviceSheet(m),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _deviceSheet(HealthMonitor m) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Neon.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final idle = m.state == LinkState.disconnected;
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Watch', style: TextStyle(fontSize: 18)),
                const SizedBox(height: 12),
                DropdownButton<BluetoothDevice>(
                  isExpanded: true,
                  value: _selected,
                  hint: const Text('Paired watch'),
                  items: [
                    for (final d in _devices)
                      DropdownMenuItem(value: d, child: Text(d.name)),
                  ],
                  onChanged: idle
                      ? (d) {
                          setState(() => _selected = d);
                          setSheet(() {});
                        }
                      : null,
                ),
                const SizedBox(height: 12),
                if (idle)
                  FilledButton(
                    onPressed: _selected == null
                        ? null
                        : () {
                            Navigator.pop(ctx);
                            m.connectWithRetry(_selected!.address);
                          },
                    child: const Text('Connect'),
                  )
                else
                  OutlinedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      m.disconnect();
                    },
                    child: const Text('Disconnect'),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ---- hero: 3D orb with heart rate ----------------------------------------

  Widget _hero(HealthMonitor m) {
    final hr = m.heartRate;
    final bpm = hr.latest?.value;
    final zone = bpm == null ? null : hr.levelOf?.call(bpm);
    final last = hr.latest;
    return GlassCard(
      glow: Neon.pink,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      radius: 32,
      onTap: () => _open(MetricDetailPage(monitor: m, metric: hr)),
      child: Column(
        children: [
          Row(
            children: [
              Hero(
                tag: 'icon-${hr.id}',
                child: const Icon(Icons.favorite_rounded, color: Neon.pink),
              ),
              const SizedBox(width: 8),
              const Text(
                'HEART RATE',
                style: TextStyle(letterSpacing: 3, fontSize: 12),
              ),
              const Spacer(),
              if (m.liveHrEnabled && m.liveHeartRate)
                const Pill('LIVE', color: Neon.pink),
            ],
          ),
          PulseOrb(
            bpm: bpm,
            color: Neon.pink,
            size: 250,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CountUp(
                  value: bpm,
                  style: const TextStyle(
                    fontSize: 62,
                    fontWeight: FontWeight.w200,
                    shadows: [Shadow(color: Neon.pink, blurRadius: 24)],
                  ),
                ),
                const Text(
                  'BPM',
                  style: TextStyle(
                    letterSpacing: 4,
                    color: Neon.textDim,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              if (zone != null) Pill(zone, color: levelColor(zone)),
              if (zone == null && bpm != null && m.userAge == null)
                const Text(
                  'Set your age for zones',
                  style: TextStyle(color: Neon.amber, fontSize: 12),
                ),
              const Spacer(),
              Text(
                last == null
                    ? 'no data yet'
                    : 'at ${last.time.hour.toString().padLeft(2, '0')}:'
                          '${last.time.minute.toString().padLeft(2, '0')}',
                style: const TextStyle(color: Neon.textDim, fontSize: 12),
              ),
              IconButton(
                tooltip: m.userAge == null
                    ? 'Set age for heart-rate zones'
                    : 'Age ${m.userAge}',
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                icon: Icon(
                  Icons.person_outline,
                  color: m.userAge == null ? Neon.amber : null,
                ),
                onPressed: () => _askAge(context, m),
              ),
              Transform.scale(
                scale: 0.75,
                child: Tooltip(
                  message: 'Live heart rate (re-checked every 30 s)',
                  child: Switch(
                    value: m.liveHrEnabled,
                    onChanged: m.setLiveHrEnabled,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _workoutsTile(HealthMonitor m) {
    final latest = m.workouts.lastOrNull;
    return GlassCard(
      glow: Neon.cyan,
      onTap: () => _open(WorkoutsPage(monitor: m)),
      child: Row(
        children: [
          const Icon(Icons.fitness_center_rounded, color: Neon.cyan),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'WORKOUTS',
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 2,
                    color: Neon.textDim,
                  ),
                ),
                Text(
                  latest == null
                      ? 'None read yet'
                      : '${m.workouts.length} saved · last ${latest.start.day}/${latest.start.month} '
                            '${formatDuration(latest.duration)}',
                  style: const TextStyle(fontSize: 15),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: Neon.textDim),
        ],
      ),
    );
  }

  // ---- tiles ----------------------------------------------------------------

  Widget _tile(HealthMonitor m, Metric metric) {
    final st = styleFor(m, metric);
    final v = metric.displayValue;
    final level = v == null ? null : metric.levelOf?.call(v);
    final spark = [for (final x in metric.today) x.value];
    return SizedBox(
      height: 190,
      child: GlassCard(
        glow: st.color,
        onTap: () => _open(MetricDetailPage(monitor: m, metric: metric)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Hero(
                  tag: 'icon-${metric.id}',
                  child: Icon(st.icon, color: st.color, size: 20),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    st.title.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 11,
                      letterSpacing: 2,
                      color: Neon.textDim,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                CountUp(
                  value: v,
                  style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w200,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  metric.unit,
                  style: const TextStyle(color: Neon.textDim, fontSize: 13),
                ),
              ],
            ),
            if (level != null) Pill(level, color: levelColor(level)),
            const Spacer(),
            SizedBox(
              height: 44,
              child: spark.length > 1
                  ? Spark(values: spark, color: st.color)
                  : const Align(
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        'no trend yet',
                        style: TextStyle(color: Neon.textDim, fontSize: 11),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stepsTile(HealthMonitor m) {
    final metric = m.steps;
    final st = styleFor(m, metric);
    final v = metric.displayValue ?? 0;
    final goal = st.goal!;
    return GlassCard(
      glow: st.color,
      onTap: () => _open(MetricDetailPage(monitor: m, metric: metric)),
      child: Row(
        children: [
          RingGauge(
            progress: v / goal,
            color: st.color,
            size: 96,
            stroke: 9,
            child: Hero(
              tag: 'icon-${metric.id}',
              child: Icon(st.icon, color: st.color, size: 30),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'STEPS TODAY',
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 2,
                    color: Neon.textDim,
                  ),
                ),
                CountUp(
                  value: metric.displayValue,
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w200,
                  ),
                ),
                Text(
                  '${(v / goal * 100).clamp(0, 999).round()}% of ${goal.round()}',
                  style: const TextStyle(color: Neon.textDim, fontSize: 12),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: Neon.textDim),
        ],
      ),
    );
  }

  Widget _sleepTile(HealthMonitor m) {
    final n = m.lastNight;
    final sc = m.lastNightScore;
    return GlassCard(
      glow: Neon.violet,
      onTap: () => _open(SleepDetailPage(monitor: m)),
      child: n == null
          ? Row(
              children: [
                const Hero(
                  tag: 'icon-sleep',
                  child: Icon(Icons.bedtime_rounded, color: Neon.violet),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    m.sleepError ?? 'No sleep in the last 36 h',
                    style: const TextStyle(color: Neon.textDim),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Neon.textDim),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.bedtime_rounded,
                      color: Neon.violet,
                      size: 20,
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'SLEEP',
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 2,
                        color: Neon.textDim,
                      ),
                    ),
                    const Spacer(),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Neon.textDim,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (sc != null) ...[
                      Hero(
                        tag: 'icon-sleep',
                        child: RingGauge(
                          progress: sc.score / 100,
                          color: scoreColor(sc.score),
                          size: 84,
                          stroke: 8,
                          child: Material(
                            type: MaterialType.transparency,
                            child: CountUp(
                              value: sc.score,
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w300,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dur(n.totalMin),
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w200,
                            ),
                          ),
                          Text(
                            '${hm(n.start)} – ${hm(n.end)}',
                            style: const TextStyle(
                              color: Neon.textDim,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                StageTimeline(night: n, height: 12),
              ],
            ),
    );
  }

  Future<void> _askAge(BuildContext context, HealthMonitor m) async {
    final c = TextEditingController(text: m.userAge?.toString() ?? '');
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Your age'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            helperText: 'Used for heart-rate zones (max = 220 - age)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              final v = int.tryParse(c.text.trim());
              Navigator.pop(ctx, v != null && v >= 5 && v <= 120 ? v : null);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != null) await m.setUserAge(result);
  }
}
