import 'package:circuit_core/circuit_core.dart' show PartType;
import 'package:material_ui/material_ui.dart';

/// Shared spacing scale (4 / 8 / 12 / 16 / 24).
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
}

/// Shared corner radius tokens (Material You Phase 2 scale).
abstract final class AppRadius {
  static const double iconBox = 12;
  static const double field = 16;
  static const double card = 20;
  static const double sheet = 28;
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
    required this.emphasis,
    required this.onEmphasis,
    required this.primary,
    required this.onPrimary,
    required this.wire,
    required this.accent,
    required this.onAccent,
    required this.stepHighlight,
    required this.warning,
    required this.warningContainer,
    required this.success,
    required this.error,
    required this.steel,
    required this.onSteel,
    required this.sand,
    required this.onSand,
    required this.probeRed,
    required this.probeBlack,
    required this.probeHalo,
  });

  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color ink;
  final Color inkMuted;
  final Color outline;
  final Color outlineStrong;
  final Color emphasis;
  final Color onEmphasis;
  final Color primary;
  final Color onPrimary;
  final Color wire;
  final Color accent;
  final Color onAccent;
  final Color stepHighlight;
  final Color warning;
  final Color warningContainer;
  final Color success;
  final Color error;
  final Color steel;
  final Color onSteel;
  final Color sand;
  final Color onSand;
  final Color probeRed;
  final Color probeBlack;
  final Color probeHalo;

  static const AppTokens light = AppTokens(
    bg: Color(0xFFF2F2F4),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF6F6F8),
    ink: Color(0xFF141518),
    inkMuted: Color(0xFF5F636B),
    outline: Color(0xFFE6E6EA),
    outlineStrong: Color(0xFF767A82),
    emphasis: Color(0xFF17181B),
    onEmphasis: Color(0xFFFFFFFF),
    primary: Color(0xFF23355F),
    onPrimary: Color(0xFFFFFFFF),
    wire: Color(0xFF23355F),
    accent: Color(0xFFEE5F12),
    onAccent: Color(0xFFFFFFFF),
    stepHighlight: Color(0xFF6D36B0),
    warning: Color(0xFF755700),
    warningContainer: Color(0xFFFFF2C2),
    success: Color(0xFF0B6E4F),
    error: Color(0xFFB3261E),
    steel: Color(0xFF4F73A8),
    onSteel: Color(0xFFFFFFFF),
    sand: Color(0xFFD9BC8C),
    onSand: Color(0xFF17181B),
    probeRed: Color(0xFFD32F2F),
    probeBlack: Color(0xFF17181B),
    probeHalo: Color(0xFFFFFFFF),
  );

  static const AppTokens dark = AppTokens(
    bg: Color(0xFF101114),
    surface: Color(0xFF1B1D21),
    surfaceAlt: Color(0xFF26292F),
    ink: Color(0xFFF1F2F4),
    inkMuted: Color(0xFFADB2BA),
    outline: Color(0xFF33373E),
    outlineStrong: Color(0xFF868C95),
    emphasis: Color(0xFFF1F2F4),
    onEmphasis: Color(0xFF141518),
    primary: Color(0xFF93B4E8),
    onPrimary: Color(0xFF0E1E3D),
    wire: Color(0xFFC3D3EE),
    accent: Color(0xFFFF8A3D),
    onAccent: Color(0xFF1F1006),
    stepHighlight: Color(0xFFC9A7F5),
    warning: Color(0xFFF0CC5C),
    warningContainer: Color(0xFF3A3008),
    success: Color(0xFF63D6AC),
    error: Color(0xFFFFB4AB),
    steel: Color(0xFF7C9CCB),
    onSteel: Color(0xFF0E1E3D),
    sand: Color(0xFFD9BC8C),
    onSand: Color(0xFF17181B),
    probeRed: Color(0xFFFF6B6B),
    probeBlack: Color(0xFF17181B),
    probeHalo: Color(0xFFF1F2F4),
  );

  /// Returns the active [AppTokens] extension, falling back to [light] or
  /// [dark] by [ThemeData.brightness] when rendered inside a bare
  /// [MaterialApp] (e.g. in unit/widget tests).
  static AppTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppTokens>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  /// Solid icon-box fill and glyph foreground color for a [PartType]:
  /// R navy, V orange, I steel, dependent sources sand, GND charcoal.
  (Color background, Color foreground) partIconBoxColors(PartType type) {
    return switch (type) {
      PartType.r => (primary, onPrimary),
      PartType.c || PartType.l => (steel, onSteel),
      PartType.v => (accent, onAccent),
      PartType.i => (steel, onSteel),
      PartType.vcvs ||
      PartType.vccs ||
      PartType.ccvs ||
      PartType.cccs => (sand, onSand),
      PartType.gnd || PartType.opamp => (emphasis, onEmphasis),
    };
  }

  /// Very soft shadow for borderless white cards.
  List<BoxShadow> get cardShadow => const [
    BoxShadow(color: Color(0x0F141518), blurRadius: 16, offset: Offset(0, 4)),
    BoxShadow(color: Color(0x08141518), blurRadius: 3, offset: Offset(0, 1)),
  ];

  /// Soft non-blur shadow for floating capsules, pills, and probe cards.
  List<BoxShadow> get capsuleShadow => const [
    BoxShadow(color: Color(0x1C141518), blurRadius: 14, offset: Offset(0, 4)),
    BoxShadow(color: Color(0x0A141518), blurRadius: 3, offset: Offset(0, 1)),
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
    Color? emphasis,
    Color? onEmphasis,
    Color? primary,
    Color? onPrimary,
    Color? wire,
    Color? accent,
    Color? onAccent,
    Color? stepHighlight,
    Color? warning,
    Color? warningContainer,
    Color? success,
    Color? error,
    Color? steel,
    Color? onSteel,
    Color? sand,
    Color? onSand,
    Color? probeRed,
    Color? probeBlack,
    Color? probeHalo,
  }) {
    return AppTokens(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      ink: ink ?? this.ink,
      inkMuted: inkMuted ?? this.inkMuted,
      outline: outline ?? this.outline,
      outlineStrong: outlineStrong ?? this.outlineStrong,
      emphasis: emphasis ?? this.emphasis,
      onEmphasis: onEmphasis ?? this.onEmphasis,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      wire: wire ?? this.wire,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      stepHighlight: stepHighlight ?? this.stepHighlight,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      success: success ?? this.success,
      error: error ?? this.error,
      steel: steel ?? this.steel,
      onSteel: onSteel ?? this.onSteel,
      sand: sand ?? this.sand,
      onSand: onSand ?? this.onSand,
      probeRed: probeRed ?? this.probeRed,
      probeBlack: probeBlack ?? this.probeBlack,
      probeHalo: probeHalo ?? this.probeHalo,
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
      emphasis: Color.lerp(emphasis, other.emphasis, t)!,
      onEmphasis: Color.lerp(onEmphasis, other.onEmphasis, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      wire: Color.lerp(wire, other.wire, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      stepHighlight: Color.lerp(stepHighlight, other.stepHighlight, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(
        warningContainer,
        other.warningContainer,
        t,
      )!,
      success: Color.lerp(success, other.success, t)!,
      error: Color.lerp(error, other.error, t)!,
      steel: Color.lerp(steel, other.steel, t)!,
      onSteel: Color.lerp(onSteel, other.onSteel, t)!,
      sand: Color.lerp(sand, other.sand, t)!,
      onSand: Color.lerp(onSand, other.onSand, t)!,
      probeRed: Color.lerp(probeRed, other.probeRed, t)!,
      probeBlack: Color.lerp(probeBlack, other.probeBlack, t)!,
      probeHalo: Color.lerp(probeHalo, other.probeHalo, t)!,
    );
  }
}
