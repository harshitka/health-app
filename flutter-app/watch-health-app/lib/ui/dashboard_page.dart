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

class _DashboardPageState extends State<DashboardPage> {
  final _monitor = HealthMonitor();
  List<BluetoothDevice> _devices = [];
  BluetoothDevice? _selected;

  @override
  void initState() {
    super.initState();
    _loadDevices();
  }

  @override
  void dispose() {
    _monitor.dispose();
    super.dispose();
  }

  Future<void> _loadDevices() async {
    final st = await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ].request();
    if (st.values.any((s) => !s.isGranted)) return;
    final list = await _monitor.pairedDevices();
    if (!mounted) return;
    setState(() {
      _devices = list;
      _selected =
          list
              .where((d) => d.name.toUpperCase().contains('HONOR CHOICE'))
              .firstOrNull ??
          list.firstOrNull;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _monitor,
      builder: (context, _) {
        final m = _monitor;
        final connected = m.state == LinkState.connected;
        final idle = m.state == LinkState.disconnected;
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
          body: ListView(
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
                          : () => m.connect(_selected!.address),
                      child: const Text('Connect'),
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
                    connected ? Icons.watch : Icons.watch_off_outlined,
                    size: 18,
                    color: connected ? Colors.teal : Colors.grey,
                  ),
                  const SizedBox(width: 6),
                  Expanded(child: Text(m.status)),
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
                              child: CircularProgressIndicator(strokeWidth: 2),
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
                  live: metric == m.heartRate && m.liveHeartRate,
                ),
              SleepCard(
                night: m.lastNight,
                naps: m.recentNaps,
                synced: m.sleepSynced,
                error: m.sleepError,
              ),
            ],
          ),
        );
      },
    );
  }
}
