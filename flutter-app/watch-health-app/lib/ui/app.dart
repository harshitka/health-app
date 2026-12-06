import 'package:flutter/material.dart';

import 'package:watch_health/ui/pages/dashboard_page.dart';
import 'package:watch_health/ui/theme/theme.dart';

class WatchHealthApp extends StatelessWidget {
  const WatchHealthApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Watch Health',
    theme: buildTheme(),
    home: const DashboardPage(),
  );
}
