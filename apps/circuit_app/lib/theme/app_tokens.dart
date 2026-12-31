import 'package:material_ui/material_ui.dart';

/// Shared spacing scale (4 / 8 / 12 / 16 / 24).
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
}

/// Shared corner radius tokens.
abstract final class AppRadius {
  static const double card = 12;
  static const double sheet = 20;
  static const double capsule = 999;
}

/// Design tokens exposed as a [ThemeExtension] for light and dark themes.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.ink,
    required this.inkMuted,
    required this.outline,
    required this.outlineStrong,
    required this.primary,
    required this.onPrimary,
    required this.wire,
    required this.stepHighlight,
    required this.warning,
    required this.warningContainer,
    required this.success,
    required this.error,
  });

  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color ink;
  final Color inkMuted;
  final Color outline;
  final Color outlineStrong;
  final Color primary;
  final Color onPrimary;
  final Color wire;
  final Color stepHighlight;
  final Color warning;
  final Color warningContainer;
  final Color success;
  final Color error;

  static const AppTokens light = AppTokens(
    bg: Color(0xFFEEF2F4),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFE3EAEE),
    ink: Color(0xFF14232E),
    inkMuted: Color(0xFF4E626F),
    outline: Color(0xFFC5D1D8),
    outlineStrong: Color(0xFF6F828E),
    primary: Color(0xFF0B5FA5),
    onPrimary: Color(0xFFFFFFFF),
    wire: Color(0xFF1E3A5F),
    stepHighlight: Color(0xFF6D36B0),
    warning: Color(0xFF8F5300),
    warningContainer: Color(0xFFFFEFD0),
    success: Color(0xFF0B6E4F),
    error: Color(0xFFB3261E),
  );

  static const AppTokens dark = AppTokens(
    bg: Color(0xFF0F1A22),
    surface: Color(0xFF172530),
    surfaceAlt: Color(0xFF20313E),
    ink: Color(0xFFE6EEF3),
    inkMuted: Color(0xFFA3B6C2),
    outline: Color(0xFF385062),
    outlineStrong: Color(0xFF6F8A9C),
    primary: Color(0xFF7CC0F5),
    onPrimary: Color(0xFF06263F),
    wire: Color(0xFFBFD4E4),
    stepHighlight: Color(0xFFC9A7F5),
    warning: Color(0xFFF5BD5C),
    warningContainer: Color(0xFF3D2E0E),
    success: Color(0xFF63D6AC),
    error: Color(0xFFFFB4AB),
  );

  /// Returns the active [AppTokens] extension, falling back to [light] or
  /// [dark] by [ThemeData.brightness] when rendered inside a bare
  /// [MaterialApp] (e.g. in unit/widget tests).
  static AppTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppTokens>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  /// Soft non-blur shadow for floating capsules and pills.
  List<BoxShadow> get capsuleShadow => const [
    BoxShadow(color: Color(0x1F0F1A22), blurRadius: 12, offset: Offset(0, 4)),
    BoxShadow(color: Color(0x0D0F1A22), blurRadius: 2, offset: Offset(0, 1)),
  ];

  @override
  AppTokens copyWith({
    Color? bg,
    Color? surface,
    Color? surfaceAlt,
    Color? ink,
    Color? inkMuted,
    Color? outline,
    Color? outlineStrong,
    Color? primary,
    Color? onPrimary,
    Color? wire,
    Color? stepHighlight,
    Color? warning,
    Color? warningContainer,
    Color? success,
    Color? error,
  }) {
    return AppTokens(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      ink: ink ?? this.ink,
      inkMuted: inkMuted ?? this.inkMuted,
      outline: outline ?? this.outline,
      outlineStrong: outlineStrong ?? this.outlineStrong,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      wire: wire ?? this.wire,
      stepHighlight: stepHighlight ?? this.stepHighlight,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      success: success ?? this.success,
      error: error ?? this.error,
    );
  }

  @override
  AppTokens lerp(covariant ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return AppTokens(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      outline: Color.lerp(outline, other.outline, t)!,
      outlineStrong: Color.lerp(outlineStrong, other.outlineStrong, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      wire: Color.lerp(wire, other.wire, t)!,
      stepHighlight: Color.lerp(stepHighlight, other.stepHighlight, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(
        warningContainer,
        other.warningContainer,
        t,
      )!,
      success: Color.lerp(success, other.success, t)!,
      error: Color.lerp(error, other.error, t)!,
    );
  }
}
