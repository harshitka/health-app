import 'package:flutter/material.dart';

import '../../health/health_monitor.dart';
import 'sparkline.dart';

class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.metric,
    this.live = false,
    this.trailing,
  });
  final Metric metric;
  final bool live;

  /// Optional control shown next to the label (e.g. the live switch).
  final Widget? trailing;

  static String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final last = metric.latest;
    final value = metric.displayValue;
    final level = value == null ? null : metric.levelOf?.call(value);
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
              width: 170,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          metric.label,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      ?trailing,
                    ],
                  ),
                  Text(
                    value == null
                        ? '--'
                        : '$value ${metric.unit}'.trim() +
                              (level == null ? '' : ' · $level'),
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
