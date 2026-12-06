import 'package:flutter/material.dart';

import 'package:watch_health/backend/services/health_monitor.dart';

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
