import 'package:circuit_core/circuit_core.dart';

/// Describes a selectable display unit and its multiplier to base SI units.
class UnitOption {
  const UnitOption({required this.label, required this.factorToBase});

  final String label;
  final double factorToBase;

  bool get isBase => factorToBase == 1.0;
}

/// Normalizes Persian (`۰-۹`), Arabic-Indic (`٠-٩`), decimal `٫`, thousands
/// separator `٬`, and Unicode minus `−` into ASCII numeric text.
///
/// Plain ASCII commas (`,`) are intentionally left untouched so they fail
/// [double.tryParse] as invalid input.
String normalizeNumericInput(String raw) {
  final buffer = StringBuffer();
  for (final rune in raw.runes) {
    if (rune >= 0x06F0 && rune <= 0x06F9) {
      // Persian digits ۰-۹
      buffer.writeCharCode(0x30 + (rune - 0x06F0));
    } else if (rune >= 0x0660 && rune <= 0x0669) {
      // Arabic-Indic digits ٠-٩
      buffer.writeCharCode(0x30 + (rune - 0x0660));
    } else if (rune == 0x066B) {
      // Persian/Arabic decimal separator ٫
      buffer.write('.');
    } else if (rune == 0x066C) {
      // Persian/Arabic thousands separator ٬ (removed)
      continue;
    } else if (rune == 0x2212) {
      // Unicode minus −
      buffer.write('-');
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString().trim();
}

/// Regex allowing ASCII, Persian, Arabic-Indic digits, decimal/thousands
/// separators, signs, scientific notation, whitespace, and comma (kept so
/// invalid plain commas surface a validation error).
final RegExp kAllowedNumericInputPattern = RegExp(
  r'[0-9\u06F0-\u06F9\u0660-\u0669.\u066B\u066C\-\u2212+eE,\s]',
);

/// Parses normalized numeric text with optional positivity validation.
({double? value, String? error, bool isEmpty}) parseNumericInput(
  String raw, {
  bool mustBePositive = false,
}) {
  final normalized = normalizeNumericInput(raw);
  if (normalized.isEmpty) {
    return (value: null, error: null, isEmpty: true);
  }
  final parsed = double.tryParse(normalized);
  if (parsed == null || !parsed.isFinite) {
    return (value: null, error: 'مقدار عددی نامعتبر است.', isEmpty: false);
  }
  if (mustBePositive && parsed <= 0) {
    return (
      value: null,
      error: 'مقدار مقاومت باید بزرگ‌تر از صفر باشد.',
      isEmpty: false,
    );
  }
  return (value: parsed, error: null, isEmpty: false);
}

/// Rounds [value] to [significantDigits] significant digits to strip binary
/// floating-point artifacts such as `4.7 * 1000 = 4700.000000000001`.
double roundToSignificantDigits(double value, int significantDigits) {
  if (!value.isFinite || value == 0.0) {
    return value == 0.0 ? 0.0 : value;
  }
  return double.parse(value.toStringAsPrecision(significantDigits));
}

/// Formats a numeric value cleanly for display inside an input field.
String formatEditableNumber(double value) {
  if (value == 0.0) return '0';
  final rounded = roundToSignificantDigits(value, 12);
  if (rounded == rounded.roundToDouble() && rounded.abs() < 1e9) {
    return rounded.round().toString();
  }
  final text = rounded.toString();
  if (text.contains('e') || text.contains('E')) return text;
  if (!text.contains('.')) return text;
  var out = text.replaceFirst(RegExp(r'0+$'), '');
  if (out.endsWith('.')) out = out.substring(0, out.length - 1);
  return out == '-0' ? '0' : out;
}

/// Unit choices offered in the Part Inspector for each [PartType].
List<UnitOption> unitOptionsForPartType(PartType type) {
  return switch (type) {
    PartType.r || PartType.ccvs => const [
      UnitOption(label: 'Ω', factorToBase: 1.0),
      UnitOption(label: 'kΩ', factorToBase: 1e3),
      UnitOption(label: 'MΩ', factorToBase: 1e6),
    ],
    PartType.c => const [
      UnitOption(label: 'pF', factorToBase: 1e-12),
      UnitOption(label: 'nF', factorToBase: 1e-9),
      UnitOption(label: 'µF', factorToBase: 1e-6),
      UnitOption(label: 'mF', factorToBase: 1e-3),
      UnitOption(label: 'F', factorToBase: 1.0),
    ],
    PartType.l => const [
      UnitOption(label: 'nH', factorToBase: 1e-9),
      UnitOption(label: 'µH', factorToBase: 1e-6),
      UnitOption(label: 'mH', factorToBase: 1e-3),
      UnitOption(label: 'H', factorToBase: 1.0),
    ],
    PartType.v => const [
      UnitOption(label: 'mV', factorToBase: 1e-3),
      UnitOption(label: 'V', factorToBase: 1.0),
      UnitOption(label: 'kV', factorToBase: 1e3),
    ],
    PartType.i => const [
      UnitOption(label: 'µA', factorToBase: 1e-6),
      UnitOption(label: 'mA', factorToBase: 1e-3),
      UnitOption(label: 'A', factorToBase: 1.0),
    ],
    PartType.vccs => const [
      UnitOption(label: 'µS', factorToBase: 1e-6),
      UnitOption(label: 'mS', factorToBase: 1e-3),
      UnitOption(label: 'S', factorToBase: 1.0),
    ],
    PartType.vcvs => const [UnitOption(label: 'V/V', factorToBase: 1.0)],
    PartType.cccs => const [UnitOption(label: 'A/A', factorToBase: 1.0)],
    PartType.gnd || PartType.opamp => const [],
  };
}

/// Picks the initial display unit when opening the Part Inspector:
/// - `null` or `0`: base SI unit (`factorToBase == 1.0`).
/// - Otherwise: largest offered unit where `|value / factor| >= 1`, else the
///   smallest offered unit.
UnitOption pickInitialUnit(PartType type, double? value) {
  final options = unitOptionsForPartType(type);
  if (options.isEmpty) {
    return const UnitOption(label: '', factorToBase: 1.0);
  }
  final base = options.firstWhere((o) => o.isBase, orElse: () => options.first);
  if (value == null || !value.isFinite || value == 0.0) {
    return base;
  }
  final sortedDesc = List<UnitOption>.from(options)
    ..sort((a, b) => b.factorToBase.compareTo(a.factorToBase));
  final absVal = value.abs();
  for (final opt in sortedDesc) {
    if (absVal / opt.factorToBase >= 1.0) {
      return opt;
    }
  }
  return sortedDesc.last;
}

/// Quick preset chip numbers for the Part Inspector (keep the active unit).
List<double> quickPresetsForPartType(PartType type) {
  return switch (type) {
    PartType.r => const [1, 2, 5, 10, 100],
    PartType.c => const [1, 10, 100],
    PartType.l => const [1, 10, 100],
    PartType.v => const [5, 9, 12, 24],
    PartType.i => const [1, 2, 5, 10],
    PartType.vcvs ||
    PartType.vccs ||
    PartType.ccvs ||
    PartType.cccs => const [1, 2, 5, 10],
    PartType.gnd || PartType.opamp => const [],
  };
}

/// Typed SI preset carrying its exact display label, unit, and scaled number.
class SiPresetOption {
  const SiPresetOption({
    required this.label,
    required this.siValue,
    required this.unitLabel,
    required this.displayNumber,
  });

  final String label;
  final double siValue;
  final String unitLabel;
  final String displayNumber;
}

/// Exact SI quick presets for reactive parts (`C` and `L`) so tapping a chip
/// sets both the exact SI value and the matching unit selector cleanly.
List<SiPresetOption> siPresetsForPartType(PartType type) {
  return switch (type) {
    PartType.c => const [
      SiPresetOption(
        label: '100 nF',
        siValue: 1e-7,
        unitLabel: 'nF',
        displayNumber: '100',
      ),
      SiPresetOption(
        label: '1 µF',
        siValue: 1e-6,
        unitLabel: 'µF',
        displayNumber: '1',
      ),
      SiPresetOption(
        label: '10 µF',
        siValue: 1e-5,
        unitLabel: 'µF',
        displayNumber: '10',
      ),
      SiPresetOption(
        label: '100 µF',
        siValue: 1e-4,
        unitLabel: 'µF',
        displayNumber: '100',
      ),
    ],
    PartType.l => const [
      SiPresetOption(
        label: '1 mH',
        siValue: 1e-3,
        unitLabel: 'mH',
        displayNumber: '1',
      ),
      SiPresetOption(
        label: '10 mH',
        siValue: 1e-2,
        unitLabel: 'mH',
        displayNumber: '10',
      ),
      SiPresetOption(
        label: '100 mH',
        siValue: 1e-1,
        unitLabel: 'mH',
        displayNumber: '100',
      ),
      SiPresetOption(
        label: '1 H',
        siValue: 1.0,
        unitLabel: 'H',
        displayNumber: '1',
      ),
    ],
    _ => const [],
  };
}
