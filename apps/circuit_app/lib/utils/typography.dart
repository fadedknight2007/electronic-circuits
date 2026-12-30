import 'package:material_ui/material_ui.dart';

/// Primary bundled offline Persian UI font family.
const String kPersianFontFamily = 'Vazirmatn';

/// Monospace fallback chain for engineering values, equations, node names,
/// pin references, and units.
const String kEngineeringFontFamily = 'monospace';
const List<String> kEngineeringFontFallback = [
  'Consolas',
  'Roboto Mono',
  'Courier New',
  'monospace',
];

const List<FontFeature> kTabularFigures = [
  FontFeature.tabularFigures(),
];

/// Returns a crisp LTR-oriented monospace/tabular [TextStyle] for engineering
/// numbers, equations, node names, pin references, and units.
TextStyle engineeringTextStyle({
  double? fontSize,
  FontWeight? fontWeight,
  Color? color,
  double? height,
  double? letterSpacing,
}) {
  return TextStyle(
    fontFamily: kEngineeringFontFamily,
    fontFamilyFallback: kEngineeringFontFallback,
    fontFeatures: kTabularFigures,
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
  );
}
