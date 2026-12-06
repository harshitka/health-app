import 'package:flutter/material.dart';

import 'package:watch_health/backend/protocol/app_messages.dart';

/// Compact watch battery level for the status bar, e.g. "🔋 56%".
class BatteryIndicator extends StatelessWidget {
  const BatteryIndicator({super.key, required this.battery, this.at});

  final BatteryInfo battery;
  final DateTime? at;

  IconData get _icon {
    if (battery.charging) return Icons.battery_charging_full;
    if (battery.full) return Icons.battery_full;
    final p = battery.percent;
    if (p >= 90) return Icons.battery_full;
    if (p >= 75) return Icons.battery_6_bar;
    if (p >= 60) return Icons.battery_5_bar;
    if (p >= 45) return Icons.battery_4_bar;
    if (p >= 30) return Icons.battery_3_bar;
    if (p >= 15) return Icons.battery_2_bar;
    return Icons.battery_alert;
  }

  @override
  Widget build(BuildContext context) {
    final low = battery.percent < 15 && !battery.charging;
    final color = low ? Theme.of(context).colorScheme.error : null;
    final label = battery.stateLabel;
    final time = at == null
        ? ''
        : ' at ${at!.hour.toString().padLeft(2, '0')}:'
              '${at!.minute.toString().padLeft(2, '0')}';
    return Tooltip(
      message:
          'Watch battery ${battery.percent}%'
          '${label.isEmpty ? '' : ', $label'}$time',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_icon, size: 16, color: color),
          Text(
            '${battery.percent}%',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
