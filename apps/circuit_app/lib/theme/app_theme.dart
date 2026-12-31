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
      scrolledUnderElevation: 0,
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
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: tokens.accent,
        foregroundColor: tokens.onAccent,
        disabledBackgroundColor: tokens.surfaceAlt,
        disabledForegroundColor: tokens.inkMuted,
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontFamily: kPersianFontFamily,
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        side: BorderSide(color: tokens.outline),
        foregroundColor: tokens.ink,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        foregroundColor: tokens.inkMuted,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        side: const WidgetStatePropertyAll(BorderSide.none),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return tokens.emphasis;
          }
          return tokens.surfaceAlt;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return tokens.onEmphasis;
          }
          return tokens.inkMuted;
        }),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: Colors.transparent,
      indicator: BoxDecoration(
        color: tokens.emphasis,
        borderRadius: BorderRadius.circular(AppRadius.capsule),
      ),
      labelColor: tokens.onEmphasis,
      unselectedLabelColor: tokens.inkMuted,
      labelStyle: const TextStyle(
        fontFamily: kPersianFontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelStyle: const TextStyle(
        fontFamily: kPersianFontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: tokens.surfaceAlt,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide(color: tokens.emphasis, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide(color: tokens.error, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide(color: tokens.error, width: 1.5),
      ),
    ),
  );
}
