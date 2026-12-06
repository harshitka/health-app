import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_health/backend/analytics/history.dart';
import 'package:watch_health/backend/models/metric.dart';
import 'package:watch_health/ui/theme/theme.dart';
import 'package:watch_health/ui/widgets/charts.dart';
import 'package:watch_health/ui/widgets/fx.dart';
import 'package:watch_health/ui/widgets/pulse_orb.dart';

Widget host(Widget w) => MaterialApp(
  theme: buildTheme(),
  home: Scaffold(
    body: Center(child: SizedBox(width: 320, child: w)),
  ),
);

void main() {
  final samples = [
    for (var i = 0; i < 50; i++)
      Sample(DateTime(2025, 5, 1, 0, i * 10), 60 + i % 20),
  ];

  testWidgets('orb renders and changes bpm without error', (t) async {
    await t.pumpWidget(host(const PulseOrb(bpm: 70, color: Neon.pink)));
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpWidget(host(const PulseOrb(bpm: 140, color: Neon.pink)));
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpWidget(host(const PulseOrb(bpm: null, color: Neon.pink)));
    await t.pump(const Duration(milliseconds: 500));
    expect(tester(t), isTrue);
  });

  testWidgets('scrub chart shows label when touched', (t) async {
    await t.pumpWidget(host(ScrubChart(samples: samples, color: Neon.cyan)));
    await t.pump(const Duration(seconds: 2));
    await t.tapAt(t.getCenter(find.byType(ScrubChart)));
    await t.pump();
    expect(find.textContaining('/5 '), findsOneWidget);
  });

  testWidgets('scrub chart with too little data', (t) async {
    await t.pumpWidget(
      host(ScrubChart(samples: samples.take(1).toList(), color: Neon.cyan)),
    );
    expect(find.text('Not enough data yet'), findsOneWidget);
  });

  testWidgets('day bars and gauges render', (t) async {
    await t.pumpWidget(
      host(
        Column(
          children: [
            DayBars(
              days: dailyPoints(samples),
              value: (d) => d.sum.toDouble(),
              color: Neon.blue,
              goal: 10000,
            ),
            const RingGauge(progress: 0.6, color: Neon.green),
            const CountUp(value: 42),
          ],
        ),
      ),
    );
    await t.pump(const Duration(seconds: 2));
    expect(find.text('42'), findsOneWidget);
  });
}

bool tester(WidgetTester t) => t.takeException() == null;
