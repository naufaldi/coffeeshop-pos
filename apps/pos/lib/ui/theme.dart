/// Coffeeshop's look, direction B "espresso and black": a warm off-white
/// counter, white cards, near-black actions and no loud accent. DESIGN.md at
/// the repo root is the source of truth; every value here is a token there.
///
/// Each color is an OKLCH choice converted to sRGB. WCAG 2 contrast: ink on
/// the canvas 15.3:1, muted text at least 5.2:1 on every surface, the dark
/// action's label 16:1, the control border 3.3:1, each status pill 5.4:1.
library;

import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';

abstract final class Palette {
  /// oklch(0.962 0.004 75): the counter, behind everything.
  static const canvas = Color(0xFFF4F2EF);

  /// oklch(0.995 0.002 75): cards, the order panel, sheets.
  static const surface = Color(0xFFFEFDFC);

  /// oklch(0.938 0.004 75): the neutral grey tile behind product art,
  /// unselected chips.
  static const surfaceMuted = Color(0xFFECEAE8);

  /// oklch(0.902 0.005 75): hairlines and card edges only.
  static const outline = Color(0xFFE1DEDB);

  /// oklch(0.640 0.008 65): edges of inputs and secondary controls (3.3:1).
  static const border = Color(0xFF908B87);

  /// oklch(0.225 0.008 55): text.
  static const ink = Color(0xFF1F1B18);

  /// oklch(0.490 0.010 60): secondary text.
  static const muted = Color(0xFF655F5B);

  /// oklch(0.235 0.010 55): the one action color, near-black espresso.
  static const action = Color(0xFF221D1A);

  /// oklch(0.985 0.003 75): text and icons on [action].
  static const onAction = Color(0xFFFBFAF8);

  /// oklch(0.320 0.010 55): a raised block on [action], such as the launch
  /// panel's mark.
  static const actionRaised = Color(0xFF37322E);

  /// oklch(0.760 0.010 65): muted text on [action] (7.8:1).
  static const onActionMuted = Color(0xFFB6B0AB);

  /// oklch(0.880 0.080 78) and oklch(0.330 0.060 65): the one warm
  /// highlight, the selected category's count (8.6:1).
  static const chip = Color(0xFFF5D29C);
  static const onChip = Color(0xFF4A2E10);
}

/// Soft status pills: foreground on its tint, each at least 5.4:1.
abstract final class Tones {
  // oklch(0.470 0.100 150) on oklch(0.950 0.035 150)
  static const success = ToneColors(
    foreground: Color(0xFF296A3B),
    container: Color(0xFFDFF6E2),
  );
  // oklch(0.500 0.105 65) on oklch(0.955 0.040 80)
  static const warning = ToneColors(
    foreground: Color(0xFF8B5511),
    container: Color(0xFFFFEED3),
  );
  // oklch(0.500 0.165 27) on oklch(0.945 0.024 25)
  static const danger = ToneColors(
    foreground: Color(0xFFAE2E2A),
    container: Color(0xFFFDE7E5),
  );
  // oklch(0.480 0.090 250) on oklch(0.950 0.020 250)
  static const info = ToneColors(
    foreground: Color(0xFF32618E),
    container: Color(0xFFE5F0FC),
  );
  static const neutral = ToneColors(
    foreground: Palette.muted,
    container: Palette.surfaceMuted,
  );
}

/// Soft lift for a white card on the canvas: a crisp contact shadow and a
/// wide ambient one, both in ink at low alpha.
const cardShadow = [
  BoxShadow(color: Color(0x0A1F1B18), blurRadius: 2, offset: Offset(0, 1)),
  BoxShadow(
    color: Color(0x0F1F1B18),
    blurRadius: 16,
    spreadRadius: -4,
    offset: Offset(0, 6),
  ),
];

/// A white card on the canvas: surface, hairline edge, [cardShadow].
BoxDecoration cardDecoration(PaymentTheme theme) => BoxDecoration(
  color: theme.surface,
  borderRadius: theme.borderRadius,
  border: Border.all(color: theme.outline),
  boxShadow: cardShadow,
);

IconData categoryIcon(MenuCategory category) => switch (category) {
  MenuCategory.coffee => Icons.coffee_outlined,
  MenuCategory.nonCoffee => Icons.local_drink_outlined,
  MenuCategory.food => Icons.bakery_dining_outlined,
};

const fontFamily = 'PlusJakartaSans';

/// Rakit's type roles on a counter tablet: 15 sp rows become 17 sp. Phones
/// and large text keep 1, so 200% text still fits (Rakit B4).
const tabletTypeScale = 1.15;

/// App-owned text: titles above the menu and the order.
abstract final class PosText {
  /// Panel titles ("Menu", "Pesanan"): tighter tracking as size grows.
  static TextStyle panelTitle({required bool tablet}) => TextStyle(
    fontFamily: fontFamily,
    fontSize: tablet ? 22 : 18,
    height: tablet ? 28 / 22 : 24 / 18,
    fontWeight: FontWeight.w700,
    letterSpacing: tablet ? -0.3 : -0.1,
    color: Palette.ink,
  );

  /// The shop's name in the top bar.
  static const brand = TextStyle(
    fontFamily: fontFamily,
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.2,
    color: Palette.ink,
  );
}

PaymentTheme paymentTheme({double typeScale = 1}) {
  final scheme = _scheme;
  return PaymentTheme.fromColorScheme(scheme).copyWith(
    accent: Palette.action,
    onAccent: Palette.onAction,
    surface: Palette.surface,
    surfaceMuted: Palette.surfaceMuted,
    outline: Palette.outline,
    border: Palette.border,
    canvas: Palette.canvas,
    textPrimary: Palette.ink,
    textSecondary: Palette.muted,
    neutral: Tones.neutral,
    info: Tones.info,
    success: Tones.success,
    warning: Tones.warning,
    danger: Tones.danger,
    radius: 16,
    controlRadius: 12,
    tagRadius: 999,
    sheetRadius: 24,
    typeScale: typeScale,
    amountWeight: FontWeight.w700,
  );
}

final _scheme = ColorScheme.fromSeed(seedColor: Palette.action).copyWith(
  primary: Palette.action,
  onPrimary: Palette.onAction,
  primaryContainer: Palette.surfaceMuted,
  onPrimaryContainer: Palette.ink,
  secondaryContainer: Palette.surfaceMuted,
  onSecondaryContainer: Palette.ink,
  surface: Palette.surface,
  onSurface: Palette.ink,
  onSurfaceVariant: Palette.muted,
  surfaceContainerLowest: Palette.surface,
  surfaceContainerLow: Palette.canvas,
  surfaceContainer: Palette.canvas,
  surfaceContainerHigh: Palette.surfaceMuted,
  surfaceContainerHighest: Palette.surfaceMuted,
  outline: Palette.border,
  outlineVariant: Palette.outline,
);

ThemeData buildTheme() {
  const transitions = PaymentPageTransitionsBuilder();
  return ThemeData(
    colorScheme: _scheme,
    fontFamily: fontFamily,
    scaffoldBackgroundColor: Palette.canvas,
    appBarTheme: const AppBarTheme(
      backgroundColor: Palette.canvas,
      foregroundColor: Palette.ink,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        fontSize: 18,
        height: 24 / 18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
        color: Palette.ink,
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Palette.surface,
      indicatorColor: Palette.surfaceMuted,
      surfaceTintColor: Colors.transparent,
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: Palette.canvas,
      indicatorColor: Palette.surfaceMuted,
    ),
    dividerTheme: const DividerThemeData(color: Palette.outline),
    // The next step of the flow fades in and rises 8 dp; going back only
    // fades. Nothing moves under reduced motion.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: transitions,
        TargetPlatform.iOS: transitions,
        TargetPlatform.windows: transitions,
        TargetPlatform.linux: transitions,
        TargetPlatform.macOS: transitions,
      },
    ),
    extensions: [paymentTheme()],
  );
}
