import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_classic_serial/flutter_bluetooth_classic.dart';
import 'package:permission_handler/permission_handler.dart';

import '../health/health_monitor.dart';
import 'log_page.dart';
import 'widgets/battery_indicator.dart';
import 'widgets/metric_card.dart';
import 'widgets/sleep_card.dart';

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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _monitor,
      builder: (context, _) {
        final m = _monitor;
        final connected = m.state == LinkState.connected;
        final idle = m.state == LinkState.disconnected;
        // Show setup or connection failures as an error until resolved.
        final error = idle ? (_setupError ?? m.connectError) : null;
        final errorColor = Theme.of(context).colorScheme.error;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Watch Health'),
            actions: [
              IconButton(
                tooltip: 'Protocol log',
                icon: const Icon(Icons.article_outlined),
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => LogPage(monitor: m))),
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () => _pullToSync(m),
            child: ListView(
              // Always scrollable, so the pull works even when content fits.
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButton<BluetoothDevice>(
                        isExpanded: true,
                        value: _selected,
                        hint: const Text('Paired watch'),
                        items: [
                          for (final d in _devices)
                            DropdownMenuItem(value: d, child: Text(d.name)),
                        ],
                        onChanged: idle
                            ? (d) => setState(() => _selected = d)
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (idle)
                      FilledButton(
                        onPressed: _selected == null
                            ? null
                            : () => m.connectWithRetry(_selected!.address),
                        child: Text(
                          m.connectError == null ? 'Connect' : 'Retry',
                        ),
                      )
                    else
                      OutlinedButton(
                        onPressed: m.disconnect,
                        child: const Text('Disconnect'),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      error != null
                          ? Icons.error_outline
                          : connected
                          ? Icons.watch
                          : Icons.watch_off_outlined,
                      size: 18,
                      color: error != null
                          ? errorColor
                          : connected
                          ? Colors.teal
                          : Colors.grey,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        error ?? m.status,
                        style: error != null
                            ? TextStyle(color: errorColor)
                            : null,
                      ),
                    ),
                    if (connected && m.battery != null) ...[
                      BatteryIndicator(battery: m.battery!, at: m.batteryAt),
                      const SizedBox(width: 4),
                    ],
                    if (connected)
                      TextButton.icon(
                        onPressed: m.syncing ? null : m.syncNow,
                        icon: m.syncing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync),
                        label: const Text('Sync'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final metric in m.metrics)
                  MetricCard(
                    metric: metric,
                    live:
                        metric == m.heartRate &&
                        m.liveHrEnabled &&
                        m.liveHeartRate,
                    trailing: metric == m.heartRate
                        ? Tooltip(
                            message: 'Live heart rate (re-checked every 30 s)',
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: m.userAge == null
                                      ? 'Set age for heart-rate zones'
                                      : 'Age ${m.userAge} (tap to change)',
                                  visualDensity: VisualDensity.compact,
                                  iconSize: 18,
                                  icon: Icon(
                                    Icons.person_outline,
                                    color: m.userAge == null
                                        ? Colors.orange
                                        : null,
                                  ),
                                  onPressed: () => _askAge(context, m),
                                ),
                                Text(
                                  'Live',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                                Transform.scale(
                                  scale: 0.7,
                                  child: Switch(
                                    value: m.liveHrEnabled,
                                    onChanged: m.setLiveHrEnabled,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : null,
                  ),
                SleepCard(
                  night: m.lastNight,
                  score: m.lastNightScore,
                  naps: m.recentNaps,
                  synced: m.sleepSynced,
                  error: m.sleepError,
                ),
              ],
            ),
          ),
        );
      },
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
