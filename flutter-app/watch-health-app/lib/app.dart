import 'package:flutter/material.dart';

import 'ui/dashboard_page.dart';

class WatchHealthApp extends StatelessWidget {
  const WatchHealthApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Watch Health',
    theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
    home: const DashboardPage(),
  );
}
