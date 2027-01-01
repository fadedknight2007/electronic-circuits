import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';

import 'circuit_analysis.dart';

/// Values with `|x| < kWhatIfZeroEpsilon` are treated as zero for change
/// detection, percentage calculation, and sign-flip checks.
const double kWhatIfZeroEpsilon = 1e-9;

/// Logarithmic slider range: `10^-1` (0.1x) to `10^+1` (10x).
const double kWhatIfMinLogScale = -1.0;
const double kWhatIfMaxLogScale = 1.0;

/// Normalizes near-zero floating point noise to exact `0.0`.
double normalizeWhatIfZero(double value) {
  if (!value.isFinite) return value;
  return value.abs() < kWhatIfZeroEpsilon ? 0.0 : value;
}

/// Returns the Persian label describing the editable numeric value of [type].
String whatIfValueLabel(PartType type) {
  return switch (type) {
    PartType.r => 'مقاومت',
    PartType.c => 'ظرفیت خازن',
    PartType.l => 'اندوکتانس سلف',
    PartType.v => 'ولتاژ',
    PartType.i => 'جریان',
    PartType.vcvs || PartType.vccs || PartType.ccvs || PartType.cccs => 'بهره',
    PartType.gnd || PartType.opamp => '',
  };
}

/// Returns `true` when the logarithmic slider can scale [baselineValue].
/// Hidden when the baseline is zero (`|x| < 1e-9`).
bool canUseWhatIfSlider(double baselineValue) =>
    baselineValue.isFinite && baselineValue.abs() >= kWhatIfZeroEpsilon;

/// Converts a slider exponent `s ∈ [-1, 1]` into a scaled value preserving the
/// sign of [baselineValue].
double valueFromWhatIfSlider(double baselineValue, double logScale) {
  final clamped = logScale.clamp(kWhatIfMinLogScale, kWhatIfMaxLogScale);
  return baselineValue * math.pow(10.0, clamped).toDouble();
}

/// Converts [currentValue] back to a clamped slider exponent `s ∈ [-1, 1]`.
/// Returns `0.0` when [baselineValue] is zero or signs do not match.
double whatIfSliderFromValue(double baselineValue, double currentValue) {
  if (!canUseWhatIfSlider(baselineValue) || !currentValue.isFinite) {
    return 0.0;
  }
  final ratio = currentValue / baselineValue;
  if (!ratio.isFinite || ratio <= 0.0) {
    return kWhatIfMinLogScale;
  }
  final exp = math.log(ratio) / math.ln10;
  return exp.clamp(kWhatIfMinLogScale, kWhatIfMaxLogScale).toDouble();
}

/// Parses and validates a raw numeric string for [type].
/// Rejects empty, non-numeric, non-finite inputs, and `R <= 0`.
({double? value, String? error}) validateWhatIfInput(
  PartType type,
  String raw,
) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return (value: null, error: 'مقدار عددی را وارد کنید.');
  }
  final parsed = double.tryParse(trimmed);
  if (parsed == null || !parsed.isFinite) {
    return (value: null, error: 'مقدار عددی نامعتبر است.');
  }
  if (type == PartType.r && parsed <= 0.0) {
    return (value: null, error: 'مقدار مقاومت باید بزرگ‌تر از صفر باشد.');
  }
  return (value: parsed, error: null);
}

/// Immutable before/after comparison for a single scalar (or nullable metric).
class ValueDelta {
  const ValueDelta._({
    required this.before,
    required this.after,
    required this.delta,
    required this.percentChange,
    required this.changed,
    required this.directionFlipped,
  });

  factory ValueDelta.compare(double? before, double? after) {
    if (before == null && after == null) {
      return const ValueDelta._(
        before: null,
        after: null,
        delta: null,
        percentChange: null,
        changed: false,
        directionFlipped: false,
      );
    }
    if (before == null || after == null) {
      return ValueDelta._(
        before: before,
        after: after,
        delta: null,
        percentChange: null,
        changed: true,
        directionFlipped: false,
      );
    }
    final normBefore = normalizeWhatIfZero(before);
    final normAfter = normalizeWhatIfZero(after);
    final rawDiff = after - before;
    final changed = rawDiff.abs() >= kWhatIfZeroEpsilon;
    final delta = changed ? normalizeWhatIfZero(rawDiff) : 0.0;

    final double? percentChange;
    if (!changed || normBefore == 0.0) {
      percentChange = null;
    } else {
      percentChange = (rawDiff / normBefore.abs()) * 100.0;
    }

    final directionFlipped = normBefore != 0.0 &&
        normAfter != 0.0 &&
        ((normBefore > 0.0) != (normAfter > 0.0));

    return ValueDelta._(
      before: normBefore,
      after: normAfter,
      delta: delta,
      percentChange: percentChange,
      changed: changed,
      directionFlipped: directionFlipped,
    );
  }

  final double? before;
  final double? after;
  final double? delta;
  final double? percentChange;
  final bool changed;
  final bool directionFlipped;
}

class NodeVoltageComparison {
  const NodeVoltageComparison({
    required this.node,
    required this.isGround,
    required this.voltage,
  });

  final String node;
  final bool isGround;
  final ValueDelta voltage;
}

class BranchComparison {
  const BranchComparison({
    required this.elementId,
    required this.type,
    required this.current,
    required this.power,
  });

  final String elementId;
  final ElementType type;
  final ValueDelta current;
  final ValueDelta power;

  bool get changed => current.changed || power.changed;
}

class QueryComparison {
  const QueryComparison({
    required this.index,
    required this.before,
    required this.after,
    required this.metrics,
  });

  final int index;
  final QueryAnswer before;
  final QueryAnswer after;
  final List<(String label, String kind, ValueDelta delta)> metrics;

  bool get changed => metrics.any((m) => m.$3.changed);
}

/// Complete comparison snapshot between a solved baseline and modified circuit.
class WhatIfComparison {
  const WhatIfComparison({
    required this.nodeVoltages,
    required this.branches,
    required this.queries,
    required this.queryErrorTitle,
    required this.queryErrorMessage,
    required this.queryErrorIds,
  });

  factory WhatIfComparison.fromResults({
    required CircuitAnalysisResult baseline,
    required CircuitAnalysisResult modified,
  }) {
    final baseSol = baseline.solution!;
    final modSol = modified.solution!;
    final baseNet = baseline.netlist!;

    final nodes = baseSol.nodeVoltages.keys.toList()..sort(_compareNodeNames);
    final nodeVoltages = [
      for (final node in nodes)
        NodeVoltageComparison(
          node: node,
          isGround: node == baseNet.ground,
          voltage: ValueDelta.compare(
            baseSol.nodeVoltages[node],
            modSol.nodeVoltages[node],
          ),
        ),
    ];

    final branches = [
      for (final el in baseNet.elements)
        BranchComparison(
          elementId: el.id,
          type: el.type,
          current: ValueDelta.compare(
            baseSol.elementCurrents[el.id],
            modSol.elementCurrents[el.id],
          ),
          power: ValueDelta.compare(
            baseSol.elementPowers[el.id],
            modSol.elementPowers[el.id],
          ),
        ),
    ];

    final queryComparisons = <QueryComparison>[];
    if (baseline.queryAnswers.isNotEmpty &&
        modified.queryErrorTitle == null &&
        baseline.queryAnswers.length == modified.queryAnswers.length) {
      for (var i = 0; i < baseline.queryAnswers.length; i++) {
        final b = baseline.queryAnswers[i];
        final a = modified.queryAnswers[i];
        final metrics = <(String, String, ValueDelta)>[];
        if (b is VoltageAnswer && a is VoltageAnswer) {
          metrics.add(('V', 'V', ValueDelta.compare(b.voltage, a.voltage)));
        } else if (b is CurrentAnswer && a is CurrentAnswer) {
          metrics.add(('I', 'I', ValueDelta.compare(b.current, a.current)));
        } else if (b is PowerAnswer && a is PowerAnswer) {
          metrics.add(('P', 'P', ValueDelta.compare(b.power, a.power)));
        } else if (b is TheveninAnswer && a is TheveninAnswer) {
          metrics.add(
            ('Vth', 'V', ValueDelta.compare(b.result.vth, a.result.vth)),
          );
          metrics.add(
            ('Isc', 'I', ValueDelta.compare(b.result.isc, a.result.isc)),
          );
          metrics.add(
            ('Rth', 'R', ValueDelta.compare(b.result.rth, a.result.rth)),
          );
        } else if (b is NortonAnswer && a is NortonAnswer) {
          metrics.add(('Isc', 'I', ValueDelta.compare(b.isc, a.isc)));
          metrics.add(('Rth', 'R', ValueDelta.compare(b.rth, a.rth)));
        }
        queryComparisons.add(
          QueryComparison(index: i, before: b, after: a, metrics: metrics),
        );
      }
    }

    return WhatIfComparison(
      nodeVoltages: nodeVoltages,
      branches: branches,
      queries: queryComparisons,
      queryErrorTitle: modified.queryErrorTitle,
      queryErrorMessage: modified.queryErrorMessage,
      queryErrorIds: modified.queryErrorIds,
    );
  }

  final List<NodeVoltageComparison> nodeVoltages;
  final List<BranchComparison> branches;
  final List<QueryComparison> queries;
  final String? queryErrorTitle;
  final String? queryErrorMessage;
  final List<String> queryErrorIds;

  static int _compareNodeNames(String a, String b) {
    final na = double.tryParse(a);
    final nb = double.tryParse(b);
    if (na != null && nb != null) return na.compareTo(nb);
    return a.compareTo(b);
  }
}

/// Applies [overrides] (part id -> new numeric value) to [baseline] immutably.
Schematic applyWhatIfOverrides(
  Schematic baseline,
  Map<String, double> overrides,
) {
  if (overrides.isEmpty) return baseline;
  return Schematic(
    version: baseline.version,
    parts: [
      for (final part in baseline.parts)
        if (overrides.containsKey(part.id))
          SchematicPart(
            id: part.id,
            type: part.type,
            pins: part.pins,
            value: overrides[part.id],
            control: part.control,
            ac: part.ac,
            confidence: part.confidence,
          )
        else
          part,
    ],
    wires: baseline.wires,
    queries: baseline.queries,
    acFrequency: baseline.acFrequency,
  );
}

/// Returns `true` if any part value in [values] differs from [baseline] by at
/// least [kWhatIfZeroEpsilon].
bool hasWhatIfChanges(Schematic baseline, Map<String, double> values) {
  for (final part in baseline.parts) {
    final baseVal = part.value;
    if (part.type == PartType.gnd || baseVal == null) continue;
    final nextVal = values[part.id];
    if (nextVal != null && (nextVal - baseVal).abs() >= kWhatIfZeroEpsilon) {
      return true;
    }
  }
  return false;
}

/// Validates a raw numeric What-If input in AC mode.
/// - `R`, `C`, `L`: strictly `> 0`.
/// - AC source amplitude: `>= 0`.
/// - Dependent source gains: finite.
({double? value, String? error}) validateAcWhatIfInput(
  SchematicPart part,
  String raw,
) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return (value: null, error: 'مقدار عددی را وارد کنید.');
  }
  final parsed = double.tryParse(trimmed);
  if (parsed == null || !parsed.isFinite) {
    return (value: null, error: 'مقدار عددی نامعتبر است.');
  }
  if (part.ac != null && parsed < 0.0) {
    return (value: null, error: 'دامنه پیک منبع AC نمی‌تواند منفی باشد.');
  }
  if ((part.type == PartType.r ||
          part.type == PartType.c ||
          part.type == PartType.l) &&
      parsed <= 0.0) {
    return (value: null, error: 'مقدار المان باید بزرگ‌تر از صفر باشد.');
  }
  return (value: parsed, error: null);
}

/// Returns the editable baseline scalar for [part] in AC mode (peak amplitude
/// for AC sources, numeric value for `R`/`C`/`L`/dependent gains).
double? acWhatIfBaselineScalar(SchematicPart part) {
  if (part.type == PartType.gnd || part.type == PartType.opamp) return null;
  if (part.ac != null) return part.ac!.amplitude;
  return part.value;
}

/// Applies AC overrides immutably. For AC sources, keeps `value: null`,
/// preserves `phaseDeg`, and preserves `acFrequency`.
Schematic applyAcWhatIfOverrides(
  Schematic baseline,
  Map<String, double> overrides,
) {
  if (overrides.isEmpty) return baseline;
  return Schematic(
    version: baseline.version,
    parts: [
      for (final part in baseline.parts)
        if (overrides.containsKey(part.id))
          part.ac != null
              ? SchematicPart(
                  id: part.id,
                  type: part.type,
                  pins: part.pins,
                  value: null,
                  control: part.control,
                  ac: AcSource(
                    amplitude: overrides[part.id]!,
                    phaseDeg: part.ac!.phaseDeg,
                  ),
                  confidence: part.confidence,
                )
              : SchematicPart(
                  id: part.id,
                  type: part.type,
                  pins: part.pins,
                  value: overrides[part.id],
                  control: part.control,
                  ac: null,
                  confidence: part.confidence,
                )
        else
          part,
    ],
    wires: baseline.wires,
    queries: baseline.queries,
    acFrequency: baseline.acFrequency,
  );
}

/// Returns `true` if any AC editable parameter changed by at least
/// [kWhatIfZeroEpsilon].
bool hasAcWhatIfChanges(Schematic baseline, Map<String, double> values) {
  for (final part in baseline.parts) {
    final baseVal = acWhatIfBaselineScalar(part);
    if (baseVal == null) continue;
    final nextVal = values[part.id];
    if (nextVal != null && (nextVal - baseVal).abs() >= kWhatIfZeroEpsilon) {
      return true;
    }
  }
  return false;
}

class AcNodeComparison {
  const AcNodeComparison({
    required this.node,
    required this.isGround,
    required this.before,
    required this.after,
  });

  final String node;
  final bool isGround;
  final Complex before;
  final Complex after;

  bool get changed => (after - before).abs >= kWhatIfZeroEpsilon;
}

class AcBranchComparison {
  const AcBranchComparison({
    required this.elementId,
    required this.type,
    required this.currentBefore,
    required this.currentAfter,
    required this.powerBefore,
    required this.powerAfter,
  });

  final String elementId;
  final ElementType type;
  final Complex currentBefore;
  final Complex currentAfter;
  final Complex powerBefore;
  final Complex powerAfter;

  bool get currentChanged =>
      (currentAfter - currentBefore).abs >= kWhatIfZeroEpsilon;
  bool get powerChanged => (powerAfter - powerBefore).abs >= kWhatIfZeroEpsilon;
  bool get changed => currentChanged || powerChanged;
}

class AcWhatIfComparison {
  const AcWhatIfComparison({
    required this.nodeVoltages,
    required this.branches,
  });

  factory AcWhatIfComparison.fromResults({
    required CircuitAnalysisResult baseline,
    required CircuitAnalysisResult modified,
  }) {
    final baseSol = baseline.acSolution!;
    final modSol = modified.acSolution!;
    final baseNet = baseline.netlist!;

    final nodes = baseSol.nodeVoltages.keys.toList()
      ..sort(WhatIfComparison._compareNodeNames);
    final nodeVoltages = [
      for (final node in nodes)
        AcNodeComparison(
          node: node,
          isGround: node == baseNet.ground,
          before: baseSol.nodeVoltages[node] ?? Complex.zero,
          after: modSol.nodeVoltages[node] ?? Complex.zero,
        ),
    ];

    final branches = [
      for (final el in baseNet.elements)
        AcBranchComparison(
          elementId: el.id,
          type: el.type,
          currentBefore: baseSol.elementCurrents[el.id] ?? Complex.zero,
          currentAfter: modSol.elementCurrents[el.id] ?? Complex.zero,
          powerBefore: baseSol.elementPowers[el.id] ?? Complex.zero,
          powerAfter: modSol.elementPowers[el.id] ?? Complex.zero,
        ),
    ];

    return AcWhatIfComparison(
      nodeVoltages: nodeVoltages,
      branches: branches,
    );
  }

  final List<AcNodeComparison> nodeVoltages;
  final List<AcBranchComparison> branches;
}
