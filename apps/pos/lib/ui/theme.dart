/// Coffeeshop's look: a warm espresso palette picked in OKLCH, Plus Jakarta
/// Sans, and Rakit's motion tokens for page changes.
///
/// Every value below is an OKLCH choice converted to sRGB. Text pairs were
/// checked against WCAG 2: secondary text is at least 5.8:1 on every
/// surface, the accent 7.8:1 on the canvas, each category label 5.9:1 on
/// its tint.
library;

import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';

abstract final class Palette {
  /// oklch(0.972 0.007 75): the counter, behind the menu.
  static const canvas = Color(0xFFF9F5F1);

  /// oklch(0.995 0.003 75): cards, the order ticket, sheets.
  static const surface = Color(0xFFFFFDFB);

  /// oklch(0.948 0.010 70)
  static const surfaceMuted = Color(0xFFF2EDE7);

  /// oklch(0.900 0.013 65): hairlines only.
  static const outline = Color(0xFFE4DCD5);

  /// oklch(0.255 0.022 50)
  static const textPrimary = Color(0xFF2C2019);

  /// oklch(0.475 0.020 55)
  static const textSecondary = Color(0xFF665952);

  /// oklch(0.430 0.095 45): roasted espresso, the one action color.
  static const accent = Color(0xFF793C1F);

  /// oklch(0.925 0.035 60): selected nav item and tab.
  static const accentContainer = Color(0xFFF9E1D0);

  /// oklch(0.235 0.025 50): the launch panel.
  static const ink = Color(0xFF281B13);

  /// oklch(0.940 0.015 75) and oklch(0.760 0.025 65) on [ink].
  static const inkText = Color(0xFFF1EAE0);
  static const inkMuted = Color(0xFFBDAEA1);
}

/// Tint and label color of a menu category: coffee, tea green, toast.
(Color background, Color foreground) categoryColors(MenuCategory category) =>
    switch (category) {
      // oklch(0.905 0.040 55) / oklch(0.420 0.090 45)
      MenuCategory.coffee => (const Color(0xFFF6D9C7), const Color(0xFF743B1F)),
      // oklch(0.905 0.045 165) / oklch(0.420 0.080 165)
      MenuCategory.nonCoffee => (
        const Color(0xFFC5EAD8),
        const Color(0xFF135B42),
      ),
      // oklch(0.905 0.060 85) / oklch(0.440 0.090 75)
      MenuCategory.food => (const Color(0xFFF2DDB3), const Color(0xFF6F4A06)),
    };

IconData categoryIcon(MenuCategory category) => switch (category) {
  MenuCategory.coffee => Icons.coffee,
  MenuCategory.nonCoffee => Icons.local_drink_outlined,
  MenuCategory.food => Icons.bakery_dining_outlined,
};

const fontFamily = 'PlusJakartaSans';

/// App-owned text that is read at arm's length on a counter tablet. Rakit's
/// own roles keep their sizes; PaymentType has no scale to raise them.
abstract final class PosText {
  static TextStyle productName({required bool tablet}) => TextStyle(
    fontFamily: fontFamily,
    fontSize: tablet ? 17 : 15,
    height: tablet ? 22 / 17 : 20 / 15,
    fontWeight: FontWeight.w600,
    color: Palette.textPrimary,
  );

  /// Screen and panel titles: tighter tracking as the size grows.
  static TextStyle panelTitle({required bool tablet}) => TextStyle(
    fontFamily: fontFamily,
    fontSize: tablet ? 22 : 17,
    height: tablet ? 28 / 22 : 24 / 17,
    fontWeight: FontWeight.w700,
    letterSpacing: tablet ? -0.2 : 0,
    color: Palette.textPrimary,
  );

  static const brand = TextStyle(
    fontFamily: fontFamily,
    fontSize: 20,
    height: 24 / 20,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.3,
    color: Palette.textPrimary,
  );
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Palette.accent).copyWith(
    primary: Palette.accent,
    onPrimary: Palette.surface,
    primaryContainer: Palette.accentContainer,
    onPrimaryContainer: Palette.accent,
    secondaryContainer: Palette.accentContainer,
    onSecondaryContainer: Palette.accent,
    surface: Palette.surface,
    onSurface: Palette.textPrimary,
    onSurfaceVariant: Palette.textSecondary,
    surfaceContainerLowest: Palette.surface,
    surfaceContainerLow: Palette.canvas,
    surfaceContainer: Palette.canvas,
    surfaceContainerHigh: Palette.surfaceMuted,
    surfaceContainerHighest: Palette.surfaceMuted,
    outlineVariant: Palette.outline,
  );
  final payment = PaymentTheme.fromColorScheme(scheme).copyWith(
    accent: Palette.accent,
    onAccent: Palette.surface,
    surface: Palette.surface,
    surfaceMuted: Palette.surfaceMuted,
    outline: Palette.outline,
    textPrimary: Palette.textPrimary,
    textSecondary: Palette.textSecondary,
    radius: 16,
    tagRadius: 999,
    controlRadius: 12,
    amountWeight: FontWeight.w700,
  );
  return ThemeData(
    colorScheme: scheme,
    fontFamily: fontFamily,
    scaffoldBackgroundColor: Palette.canvas,
    appBarTheme: const AppBarTheme(
      backgroundColor: Palette.canvas,
      foregroundColor: Palette.textPrimary,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        fontSize: 20,
        height: 26 / 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: Palette.textPrimary,
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Palette.surface,
      indicatorColor: Palette.accentContainer,
      surfaceTintColor: Colors.transparent,
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: Palette.canvas,
      indicatorColor: Palette.accentContainer,
    ),
    dividerTheme: const DividerThemeData(color: Palette.outline),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: _RakitPageTransitions(),
        TargetPlatform.iOS: _RakitPageTransitions(),
        TargetPlatform.windows: _RakitPageTransitions(),
        TargetPlatform.linux: _RakitPageTransitions(),
        TargetPlatform.macOS: _RakitPageTransitions(),
      },
    ),
    extensions: [payment],
  );
}

/// The next step of the flow (cart, pay, receipt) fades in and rises 8 dp
/// with Rakit's [PaymentMotion.fadeRise]; going back only fades. Enter
/// takes 220 ms, the exit 150 ms. Under reduced motion nothing moves or
/// fades; the route still waits out its duration before the page goes.
class _RakitPageTransitions extends PageTransitionsBuilder {
  const _RakitPageTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 150);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (PaymentMotion.of(context).reduced) return child;
    return PaymentMotion.fadeRise(
      child,
      animation,
      back: animation.status == AnimationStatus.reverse,
    );
  }
}
