/// Coffeeshop's look: cool off-white counter (`#F2F3F8`), white rounded cards,
/// dark icon rail (`#202022`), dark selected category pill (`#242424`), and
/// indigo primary actions (`#354CC0`). DESIGN.md at the repo root is the
/// source of truth; every value here is a token there.
library;

import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

abstract final class Palette {
  /// Cool off-white counter behind cards, catalog and top bar.
  static const canvas = Color(0xFFF2F3F8);

  /// Cards, the floating order ticket, search input and sheets.
  static const surface = Color(0xFFFFFFFF);

  /// Subtle neutral fill behind thumbnails, pill steppers and neutral badges.
  static const surfaceMuted = Color(0xFFF3F4F8);

  /// Hairlines and subtle card/input resting edges.
  static const outline = Color(0xFFE4E5EC);

  /// Edges of inputs and secondary controls (4.1:1 on white).
  static const border = Color(0xFF7A7C8C);

  /// Primary text.
  static const ink = Color(0xFF19191B);

  /// Secondary text and muted prices.
  static const muted = Color(0xFF54535E);

  /// Primary action indigo (`#354CC0`, 7.3:1 with white).
  static const action = Color(0xFF354CC0);

  /// Text and icons on [action] and [chipSelected].
  static const onAction = Color(0xFFFFFFFF);

  /// Soft indigo tint (operator avatar, subtle action badges).
  static const actionTint = Color(0xFFDDDFF7);

  /// Indigo foreground on [actionTint] (7.9:1).
  static const onActionTint = Color(0xFF2E398F);

  /// Dark navigation rail and launch brand panel.
  static const rail = Color(0xFF202022);

  /// Raised surface on [rail] (launch mark container).
  static const railRaised = Color(0xFF2C2D33);

  /// Inactive icon/muted text on [rail] (8.9:1).
  static const railIcon = Color(0xFFBBBCC3);

  /// Active icon/text on [rail] (16.1:1).
  static const railIconActive = Color(0xFFFFFFFF);

  /// Coffee mark accent on [rail] (5.8:1).
  static const railLogo = Color(0xFF798AFF);

  /// Selected category chip fill (15.3:1 with white).
  static const chipSelected = Color(0xFF242424);
}

/// Soft status pills: foreground on its tint, each at least 5.4:1.
abstract final class Tones {
  static const success = ToneColors(
    foreground: Color(0xFF296A3B),
    container: Color(0xFFDFF6E2),
  );
  static const warning = ToneColors(
    foreground: Color(0xFF8B5511),
    container: Color(0xFFFFEED3),
  );
  static const danger = ToneColors(
    foreground: Color(0xFFAE2E2A),
    container: Color(0xFFFDE7E5),
  );
  static const info = ToneColors(
    foreground: Color(0xFF32618E),
    container: Color(0xFFE5F0FC),
  );
  static const neutral = ToneColors(
    foreground: Palette.muted,
    container: Palette.surfaceMuted,
  );
}

/// Minimal contact lift for white cards on `#F2F3F8`.
const cardShadow = [
  BoxShadow(color: Color(0x0819191B), blurRadius: 2, offset: Offset(0, 1)),
  BoxShadow(
    color: Color(0x0A19191B),
    blurRadius: 12,
    spreadRadius: -4,
    offset: Offset(0, 4),
  ),
];

/// Radius for the top search field.
const searchRadius = 14.0;

/// A white card on the canvas: surface, subtle hairline edge, minimal lift.
BoxDecoration cardDecoration(PaymentTheme theme) => BoxDecoration(
  color: theme.surface,
  borderRadius: theme.borderRadius,
  border: Border.all(color: theme.outline),
  boxShadow: cardShadow,
);

const fontFamily = 'PlusJakartaSans';

/// App-owned text: panel titles and brand text.
abstract final class PosText {
  /// Panel titles ("Detail pesanan"): tighter tracking as size grows.
  static TextStyle panelTitle({required bool tablet}) => TextStyle(
    fontFamily: fontFamily,
    fontSize: tablet ? 22 : 18,
    height: tablet ? 28 / 22 : 24 / 18,
    fontWeight: FontWeight.w700,
    letterSpacing: tablet ? -0.4 : -0.2,
    color: Palette.ink,
  );

  /// The shop's name in compact bars.
  static const brand = TextStyle(
    fontFamily: fontFamily,
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.2,
    color: Palette.ink,
  );
}

/// Pill-shaped controls (radius 999).
ThemeData pillControls(BuildContext context) {
  final material = Theme.of(context);
  final theme = PaymentTheme.of(context);
  return material.copyWith(
    extensions: [
      ...material.extensions.values,
      theme.copyWith(controlRadius: theme.tagRadius),
    ],
  );
}

/// Scoped theme for `PaymentCategoryChips`: dark `#242424` active pill.
ThemeData categoryChipTheme(BuildContext context) {
  final material = Theme.of(context);
  final theme = PaymentTheme.of(context);
  return material.copyWith(
    extensions: [
      ...material.extensions.values,
      theme.copyWith(
        accent: Palette.chipSelected,
        onAccent: Palette.onAction,
        controlRadius: theme.tagRadius,
        cardBorder: Palette.outline,
      ),
    ],
  );
}

/// Scoped field theme for the top white `PaymentTextField.search`.
ThemeData searchFieldTheme(BuildContext context) {
  final material = Theme.of(context);
  return material.copyWith(
    extensions: [
      ...material.extensions.values,
      PaymentFieldTheme(
        fillColor: Palette.surface,
        borderColor: Palette.outline,
        borderRadius: BorderRadius.circular(searchRadius),
      ),
    ],
  );
}

PaymentTheme paymentTheme() {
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
    radius: 20,
    controlRadius: 12,
    tagRadius: 999,
    sheetRadius: 24,
    // Rakit's roles grow 15% once the shortest side reaches 600 dp, so a
    // 15 sp row reads 17 sp from arm's length. Phones and large text keep 1
    // so 200% still fits (DESIGN.md, Type).
    typeScaleByShortestSide: const {600: 1.15},
    cardBorder: Palette.outline,
    amountWeight: FontWeight.w700,
  );
}

final _scheme = ColorScheme.fromSeed(seedColor: Palette.action).copyWith(
  primary: Palette.action,
  onPrimary: Palette.onAction,
  primaryContainer: Palette.actionTint,
  onPrimaryContainer: Palette.onActionTint,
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
