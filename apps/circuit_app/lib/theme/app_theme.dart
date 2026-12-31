import 'package:material_ui/material_ui.dart';

import '../utils/typography.dart';
import 'app_tokens.dart';

/// Builds the Material 3 theme for [brightness] mapped onto [AppTokens].
ThemeData buildAppTheme(Brightness brightness) {
  final tokens = brightness == Brightness.dark
      ? AppTokens.dark
      : AppTokens.light;

  final colorScheme =
      ColorScheme.fromSeed(
        seedColor: tokens.primary,
        brightness: brightness,
      ).copyWith(
        surface: tokens.surface,
        onSurface: tokens.ink,
        onSurfaceVariant: tokens.inkMuted,
        outline: tokens.outlineStrong,
        outlineVariant: tokens.outline,
        primary: tokens.primary,
        onPrimary: tokens.onPrimary,
        error: tokens.error,
        surfaceContainerLow: tokens.surfaceAlt,
        surfaceContainerHighest: tokens.surfaceAlt,
      );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: kPersianFontFamily,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: tokens.bg,
    extensions: [tokens],
    appBarTheme: AppBarTheme(
      backgroundColor: tokens.surface,
      foregroundColor: tokens.ink,
      elevation: 0,
      scrolledUnderElevation: 1,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: tokens.outline,
      space: 1,
      thickness: 1,
    ),
  );
}
