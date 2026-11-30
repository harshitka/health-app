import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_classic_serial/flutter_bluetooth_classic.dart';
import 'package:permission_handler/permission_handler.dart';

import 'health/health_monitor.dart';

void main() => runApp(const WatchHealthApp());

class WatchHealthApp extends StatelessWidget {
  const WatchHealthApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Watch Health',
    theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
    home: const DashboardPage(),
  );
}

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
            ],
          ),
        );
      },
    );
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard({super.key, required this.metric, this.live = false});
  final Metric metric;
  final bool live;

  static String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final last = metric.latest;
    final value = metric.displayValue;
    final today = metric.today.map((s) => s.value).toList();
    final sub = [
      if (last != null && !metric.sumToday) 'at ${_hm(last.time)}',
      if (last != null && metric.sumToday) 'up to ${_hm(last.time)}',
      if (live) 'live',
      if (metric.lastSync != null) 'synced ${_hm(metric.lastSync!)}',
      if (metric.error != null) metric.error!,
    ].join(' · ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            SizedBox(
              width: 130,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    metric.label,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  Text(
                    value == null ? '--' : '$value ${metric.unit}'.trim(),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(
                    sub.isEmpty ? 'no data yet' : sub,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 56,
                child: CustomPaint(painter: Sparkline(today)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LogPage extends StatelessWidget {
  const LogPage({super.key, required this.monitor});
  final HealthMonitor monitor;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Protocol log')),
    body: ListenableBuilder(
      listenable: monitor,
      builder: (_, _) => ListView.builder(
        reverse: true,
        padding: const EdgeInsets.all(8),
        itemCount: monitor.log.length,
        itemBuilder: (_, i) => Text(
          monitor.log[monitor.log.length - 1 - i],
          style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
        ),
      ),
    ),
  );
}

/// Minimal line chart of a series of values.
class Sparkline extends CustomPainter {
  Sparkline(List<int> values) : values = List.of(values);
  final List<int> values;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final lo = values.reduce((a, b) => a < b ? a : b) - 1;
    final hi = values.reduce((a, b) => a > b ? a : b) + 1;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height * (1 - (values[i] - lo) / (hi - lo));
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.teal
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(Sparkline old) => true;
}
