import 'package:flutter/material.dart';

/// Colour palette and theme for the neon dark UI.
class Neon {
  static const bg = Color(0xFF04060D);
  static const surface = Color(0xFF0B1020);
  static const cyan = Color(0xFF00E5FF);
  static const pink = Color(0xFFFF2E93);
  static const green = Color(0xFF00F5A0);
  static const amber = Color(0xFFFFB020);
  static const violet = Color(0xFF8B5CF6);
  static const blue = Color(0xFF3D8BFF);
  static const textDim = Color(0xFF8A94B2);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Neon.cyan,
      brightness: Brightness.dark,
      surface: Neon.surface,
    ),
    scaffoldBackgroundColor: Neon.bg,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: Colors.white,
      displayColor: Colors.white,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: _FadeSlideTransitions()},
    ),
  );
}

/// Smooth fade plus small upward slide for every page push.
class _FadeSlideTransitions extends PageTransitionsBuilder {
  const _FadeSlideTransitions();
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curve = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(curve),
        child: ScaleTransition(
          scale: Tween(begin: 0.97, end: 1.0).animate(curve),
          child: child,
        ),
      ),
    );
  }
}
