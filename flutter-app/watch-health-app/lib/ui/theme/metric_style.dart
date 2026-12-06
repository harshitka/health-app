import 'package:flutter/material.dart';

import 'package:watch_health/backend/services/health_monitor.dart';
import 'package:watch_health/ui/theme/theme.dart';

/// Look and wording of one metric across the dashboard and its detail page.
class MetricStyle {
  const MetricStyle(this.color, this.icon, this.title, this.blurb, {this.goal});
  final Color color;
  final IconData icon;
  final String title;
  final String blurb;
  final double? goal;
}

MetricStyle styleFor(HealthMonitor m, Metric metric) {
  if (identical(metric, m.heartRate)) {
    return const MetricStyle(
      Neon.pink,
      Icons.favorite_rounded,
      'Heart rate',
      'Beats per minute. Zones use max HR = 220 - age.',
    );
  }
  if (identical(metric, m.spo2)) {
    return const MetricStyle(
      Neon.green,
      Icons.bubble_chart_rounded,
      'Blood oxygen',
      'SpO2. 90% and above is normal, 70 to 89% is low.',
    );
  }
  if (identical(metric, m.stress)) {
    return const MetricStyle(
      Neon.amber,
      Icons.bolt_rounded,
      'Stress',
      'Score from the watch. 1-29 relaxed, 30-59 normal, 60-79 medium, 80+ high.',
    );
  }
  return const MetricStyle(
    Neon.blue,
    Icons.directions_walk_rounded,
    'Steps',
    'Steps counted by the watch. Daily goal 10,000.',
    goal: 10000,
  );
}

/// Colour for a band label such as "Normal" or "High".
Color levelColor(String? level) => switch (level) {
  'Low' || 'High' || 'Anaerobic' => Neon.pink,
  'Medium' || 'Aerobic' => Neon.amber,
  _ => Neon.green,
};
