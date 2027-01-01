import 'package:circuit_core/circuit_core.dart';

import '../state/circuit_analysis.dart';
import '../state/schematic_editor.dart';

/// Operating mode of the on-canvas multimeter.
enum MultimeterMode { voltage, current, power, thevenin }

/// Which probe slot moves on the next tap in `V` or `Th` mode.
enum ActiveProbeSlot { red, black }

/// Returns the first GND [PinRef] in part order, or `null` if none exists.
PinRef? findGroundPinRef(Schematic schematic) {
  for (final part in schematic.parts) {
    if (part.type == PartType.gnd) {
      return PinRef(part: part.id, pin: part.type.pinNames[0]);
    }
  }
  return null;
}

/// Returns the [GridPoint] corresponding to [ref], or `null` if missing.
GridPoint? pointForPinRef(Schematic schematic, PinRef ref) {
  for (final part in schematic.parts) {
    if (part.id != ref.part) continue;
    final idx = part.type.indexOfPin(ref.pin);
    if (idx < 0 || idx >= part.pins.length) return null;
    return part.pins[idx];
  }
  return null;
}

/// Computes the branch voltage `v(a) - v(b)` across [part], or `null` when
/// node mappings or voltages are unavailable.
double? branchVoltageForPart(
  SchematicPart part,
  Map<GridPoint, String>? nodeOfPoint,
  Solution? solution,
) {
  if (part.type == PartType.gnd ||
      part.pins.length < 2 ||
      nodeOfPoint == null ||
      solution == null) {
    return null;
  }
  final nodeA = nodeOfPoint[part.pins[0]];
  final nodeB = nodeOfPoint[part.pins[1]];
  if (nodeA == null || nodeB == null) return null;
  final va = solution.nodeVoltages[nodeA];
  final vb = solution.nodeVoltages[nodeB];
  if (va == null || vb == null) return null;
  return va - vb;
}

/// Maps a tapped [point] to a [PinRef] belonging to the same electrical node:
/// 1. Exact tapped pin if [point] coincides with a part pin.
/// 2. The GND pin if the node is ground.
/// 3. Otherwise, the first part pin on that node in part order.
/// Returns `null` if [point] is not on a node containing any part pin.
PinRef? mapPointToPinRef(
  Schematic schematic,
  ConversionResult? conversion,
  GridPoint point,
) {
  // 1. Exact pin match (first in part order).
  for (final part in schematic.parts) {
    final names = part.type.pinNames;
    for (var i = 0; i < part.pins.length; i++) {
      if (part.pins[i] == point) {
        return PinRef(part: part.id, pin: names[i]);
      }
    }
  }

  final nodeOfPoint = conversion?.nodeOfPoint;
  if (nodeOfPoint == null) return null;
  final node = nodeOfPoint[point];
  if (node == null) return null;

  return _pinRefForNode(schematic, conversion!, node);
}

/// Maps a tapped wire point (using any endpoint of the tapped segment) to a
/// [PinRef] on the same electrical node.
PinRef? mapWireToPinRef(
  Schematic schematic,
  ConversionResult? conversion,
  GridPoint segA,
  GridPoint segB,
) {
  final nodeOfPoint = conversion?.nodeOfPoint;
  if (nodeOfPoint == null) return null;
  final node = nodeOfPoint[segA] ?? nodeOfPoint[segB];
  if (node == null) return null;
  return _pinRefForNode(schematic, conversion!, node);
}

PinRef? _pinRefForNode(
  Schematic schematic,
  ConversionResult conversion,
  String node,
) {
  final groundName = conversion.netlist.ground;
  final nodeOfPoint = conversion.nodeOfPoint;

  if (node == groundName) {
    final gndPin = findGroundPinRef(schematic);
    if (gndPin != null) {
      final pt = pointForPinRef(schematic, gndPin);
      if (pt != null && nodeOfPoint[pt] == groundName) {
        return gndPin;
      }
    }
  }

  for (final part in schematic.parts) {
    final names = part.type.pinNames;
    for (var i = 0; i < part.pins.length; i++) {
      if (nodeOfPoint[part.pins[i]] == node) {
        return PinRef(part: part.id, pin: names[i]);
      }
    }
  }
  return null;
}

/// Returns `true` when [candidate] matches an existing query in [existing]
/// by kind, pin refs/element id, and exclude set.
bool isDuplicateQuery(List<SchematicQuery> existing, SchematicQuery candidate) {
  for (final q in existing) {
    if (_queriesEqual(q, candidate)) return true;
  }
  return false;
}

bool _queriesEqual(SchematicQuery a, SchematicQuery b) {
  if (a.kind != b.kind) return false;
  switch ((a, b)) {
    case (
      SchematicVoltageQuery(between: final ba),
      SchematicVoltageQuery(between: final bb),
    ):
      return ba[0] == bb[0] && ba[1] == bb[1];
    case (
      SchematicCurrentQuery(element: final ea),
      SchematicCurrentQuery(element: final eb),
    ):
      return ea == eb;
    case (
      SchematicPowerQuery(element: final ea),
      SchematicPowerQuery(element: final eb),
    ):
      return ea == eb;
    case (
      SchematicTheveninQuery(port: final pa, exclude: final xa),
      SchematicTheveninQuery(port: final pb, exclude: final xb),
    ):
      return pa[0] == pb[0] && pa[1] == pb[1] && _sameStringSet(xa, xb);
    case (
      SchematicNortonQuery(port: final pa, exclude: final xa),
      SchematicNortonQuery(port: final pb, exclude: final xb),
    ):
      return pa[0] == pb[0] && pa[1] == pb[1] && _sameStringSet(xa, xb);
    default:
      return false;
  }
}

bool _sameStringSet(List<String> a, List<String> b) {
  final sa = a.toSet();
  final sb = b.toSet();
  return sa.length == sb.length && sa.containsAll(sb);
}

/// Computes voltage reading between [redPin] and [blackPin] (or ground when
/// [blackPin] is null).
({double? voltage, PinRef? effectiveBlack, String? error})
computeMultimeterVoltage({
  required Schematic schematic,
  required ConversionResult? conversion,
  required Solution? solution,
  required PinRef? redPin,
  required PinRef? blackPin,
}) {
  if (redPin == null) {
    return (voltage: null, effectiveBlack: null, error: null);
  }
  final nodeOfPoint = conversion?.nodeOfPoint;
  if (nodeOfPoint == null || solution == null) {
    return (voltage: null, effectiveBlack: null, error: 'مدار قابل حل نیست.');
  }
  final effectiveBlack = blackPin ?? findGroundPinRef(schematic);
  if (effectiveBlack == null) {
    return (
      voltage: null,
      effectiveBlack: null,
      error: 'گره زمین برای مرجع یافت نشد.',
    );
  }
  final redPt = pointForPinRef(schematic, redPin);
  final blackPt = pointForPinRef(schematic, effectiveBlack);
  if (redPt == null || blackPt == null) {
    return (
      voltage: null,
      effectiveBlack: effectiveBlack,
      error: 'پین انتخاب‌شده معتبر نیست.',
    );
  }
  final redNode = nodeOfPoint[redPt];
  final blackNode = nodeOfPoint[blackPt];
  if (redNode == null || blackNode == null) {
    return (
      voltage: null,
      effectiveBlack: effectiveBlack,
      error: 'این نقطه به هیچ گره نام‌گذاری‌شده‌ای متصل نیست.',
    );
  }
  final vr = solution.nodeVoltages[redNode];
  final vb = solution.nodeVoltages[blackNode];
  if (vr == null || vb == null) {
    return (
      voltage: null,
      effectiveBlack: effectiveBlack,
      error: 'ولتاژ گره در دسترس نیست.',
    );
  }
  return (voltage: vr - vb, effectiveBlack: effectiveBlack, error: null);
}

/// Solves a live Thevenin preview for [port] and [exclude] without mutating
/// [schematic].
({TheveninResult? result, String? errorTitle, String? errorMessage})
solveTheveninPreview({
  required Schematic schematic,
  required PinRef plus,
  required PinRef minus,
  required List<String> exclude,
}) {
  final query = SchematicTheveninQuery([plus, minus], exclude: exclude);
  final preview = SchematicEditor.replaceQueries(schematic, [query]);
  final result = CircuitAnalysisResult.analyze(preview);
  if (result.queryErrorTitle != null) {
    return (
      result: null,
      errorTitle: result.queryErrorTitle,
      errorMessage: result.queryErrorMessage,
    );
  }
  if (result.queryAnswers.isNotEmpty) {
    final ans = result.queryAnswers.first;
    if (ans is TheveninAnswer) {
      return (result: ans.result, errorTitle: null, errorMessage: null);
    }
  }
  return (
    result: null,
    errorTitle: result.errorTitle ?? 'خطا در محاسبه معادل تونن',
    errorMessage: result.errorMessage,
  );
}

/// Trials adding [query] to [schematic] before saving. Returns a Persian error
/// message if adding this query introduces a query error when [baseline] had
/// none (which would hide all query answers).
String? validateQueryBeforeSave({
  required Schematic schematic,
  required CircuitAnalysisResult baseline,
  required SchematicQuery query,
}) {
  if (isDuplicateQuery(schematic.queries, query)) {
    return 'این پرسش قبلاً ذخیره شده است';
  }
  final trialSchematic = SchematicEditor.addQuery(schematic, query);
  final trialAnalysis = CircuitAnalysisResult.analyze(trialSchematic);
  if (baseline.queryErrorTitle == null &&
      trialAnalysis.queryErrorTitle != null) {
    return trialAnalysis.queryErrorMessage ?? trialAnalysis.queryErrorTitle;
  }
  return null;
}
