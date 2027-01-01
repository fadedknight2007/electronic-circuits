import 'dart:ui' show Offset;

import 'package:circuit_core/circuit_core.dart';

import '../state/circuit_analysis.dart';
import '../state/schematic_editor.dart';
import 'grid_geometry.dart';

/// Drawn position of a multimeter probe separated from its logical [pinRef]:
/// either an exact part pin, or a fractional point along wire segment [wireA]-[wireB].
class ProbeAnchor {
  const ProbeAnchor.pin({required this.pinRef, required this.point})
    : wireA = null,
      wireB = null,
      t = null;

  const ProbeAnchor.wire({
    required this.pinRef,
    required GridPoint this.wireA,
    required GridPoint this.wireB,
    required double this.t,
  }) : point = null;

  /// Logical pin reference used for readings and saved queries.
  final PinRef pinRef;

  /// Exact grid point when anchored to a part pin.
  final GridPoint? point;

  /// Start/end grid points when anchored on a wire segment.
  final GridPoint? wireA;
  final GridPoint? wireB;

  /// Fraction `[0, 1]` along `[wireA, wireB]`.
  final double? t;

  bool get isPin => point != null;
  bool get isWire => wireA != null && wireB != null && t != null;

  /// Scene-space pixel position of the probe tip under [geometry].
  Offset toOffset(GridGeometry geometry) {
    if (point != null) {
      return geometry.toOffset(point!);
    }
    final a = geometry.toOffset(wireA!);
    final b = geometry.toOffset(wireB!);
    final frac = t!.clamp(0.0, 1.0);
    return Offset(a.dx + (b.dx - a.dx) * frac, a.dy + (b.dy - a.dy) * frac);
  }

  /// Fractional grid coordinates `(gx, gy)` of the probe tip.
  (double gx, double gy) toGridDouble() {
    if (point != null) {
      return (point!.x.toDouble(), point!.y.toDouble());
    }
    final frac = t!.clamp(0.0, 1.0);
    return (
      wireA!.x + (wireB!.x - wireA!.x) * frac,
      wireA!.y + (wireB!.y - wireA!.y) * frac,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProbeAnchor &&
          other.pinRef == pinRef &&
          other.point == point &&
          other.wireA == wireA &&
          other.wireB == wireB &&
          other.t == t);

  @override
  int get hashCode => Object.hash(pinRef, point, wireA, wireB, t);
}

/// Finds the nearest valid [ProbeAnchor] at scene position [scenePos]:
/// - A pin captures within [pinRadiusScene] (zoom-independent).
/// - Otherwise, the nearest wire point within [wireRadiusScene] wins.
/// - Returns `null` if nothing is within range or the target net has no pin.
ProbeAnchor? findNearestProbeAnchor({
  required Schematic schematic,
  required ConversionResult? conversion,
  required GridGeometry geometry,
  required Offset scenePos,
  required double pinRadiusScene,
  required double wireRadiusScene,
}) {
  // 1. Part pins (exact small capture radius).
  ProbeAnchor? bestPinAnchor;
  var bestPinDist = double.infinity;
  for (final part in schematic.parts) {
    final names = part.type.pinNames;
    for (var i = 0; i < part.pins.length; i++) {
      final pt = part.pins[i];
      final d = (scenePos - geometry.toOffset(pt)).distance;
      if (d <= pinRadiusScene && d < bestPinDist) {
        bestPinDist = d;
        bestPinAnchor = ProbeAnchor.pin(
          pinRef: PinRef(part: part.id, pin: names[i]),
          point: pt,
        );
      }
    }
  }
  if (bestPinAnchor != null) return bestPinAnchor;

  // 2. Nearest point on any wire segment.
  GridPoint? bestA;
  GridPoint? bestB;
  double bestT = 0.0;
  var bestWireDist = double.infinity;
  for (final wire in schematic.wires) {
    for (var i = 0; i < wire.length - 1; i++) {
      final wa = wire[i];
      final wb = wire[i + 1];
      final a = geometry.toOffset(wa);
      final b = geometry.toOffset(wb);
      final dx = b.dx - a.dx;
      final dy = b.dy - a.dy;
      final lenSq = dx * dx + dy * dy;
      if (lenSq == 0.0) continue;
      final t =
          (((scenePos.dx - a.dx) * dx + (scenePos.dy - a.dy) * dy) / lenSq)
              .clamp(0.0, 1.0);
      final proj = Offset(a.dx + t * dx, a.dy + t * dy);
      final d = (scenePos - proj).distance;
      if (d <= wireRadiusScene && d < bestWireDist) {
        bestWireDist = d;
        bestA = wa;
        bestB = wb;
        bestT = t;
      }
    }
  }
  if (bestA == null || bestB == null) return null;

  final pinRef = mapWireToPinRef(schematic, conversion, bestA, bestB);
  if (pinRef == null) return null;
  return ProbeAnchor.wire(pinRef: pinRef, wireA: bestA, wireB: bestB, t: bestT);
}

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

/// Computes the branch voltage `v(a) - v(b)` across a two-terminal [part],
/// or `v(out)` for an op-amp, or `null` when node mappings or voltages are
/// unavailable.
double? branchVoltageForPart(
  SchematicPart part,
  Map<GridPoint, String>? nodeOfPoint,
  Solution? solution,
) {
  if (part.type == PartType.gnd || nodeOfPoint == null || solution == null) {
    return null;
  }
  if (part.type == PartType.opamp) {
    final nodeOut = nodeOfPoint[part.pins[2]];
    if (nodeOut == null) return null;
    return solution.nodeVoltages[nodeOut];
  }
  if (part.pins.length < 2) return null;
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

/// Computes the AC branch voltage phasor `V(a) - V(b)` for a two-pin part, or
/// `V(out)` for an op-amp.
Complex? branchAcVoltageForPart(
  SchematicPart part,
  Map<GridPoint, String>? nodeOfPoint,
  AcSolution? acSolution,
) {
  if (part.type == PartType.gnd || nodeOfPoint == null || acSolution == null) {
    return null;
  }
  if (part.type == PartType.opamp) {
    final nodeOut = nodeOfPoint[part.pins[2]];
    return nodeOut != null ? acSolution.nodeVoltages[nodeOut] : null;
  }
  if (part.pins.length < 2) return null;
  final nodeA = nodeOfPoint[part.pins[0]];
  final nodeB = nodeOfPoint[part.pins[1]];
  if (nodeA == null || nodeB == null) return null;
  final va = acSolution.nodeVoltages[nodeA];
  final vb = acSolution.nodeVoltages[nodeB];
  if (va == null || vb == null) return null;
  return va - vb;
}

/// Computes AC differential voltage phasor between [redPin] and [blackPin]
/// (or ground when [blackPin] is null).
({Complex? voltage, PinRef? effectiveBlack, String? error})
computeMultimeterAcVoltage({
  required Schematic schematic,
  required ConversionResult? conversion,
  required AcSolution? acSolution,
  required PinRef? redPin,
  required PinRef? blackPin,
}) {
  if (redPin == null) {
    return (voltage: null, effectiveBlack: null, error: null);
  }
  final nodeOfPoint = conversion?.nodeOfPoint;
  if (nodeOfPoint == null || acSolution == null) {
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
  final vr = acSolution.nodeVoltages[redNode];
  final vb = acSolution.nodeVoltages[blackNode];
  if (vr == null || vb == null) {
    return (
      voltage: null,
      effectiveBlack: effectiveBlack,
      error: 'ولتاژ فازوری گره در دسترس نیست.',
    );
  }
  return (voltage: vr - vb, effectiveBlack: effectiveBlack, error: null);
}

/// Solves a live AC Thevenin preview for [port] and [exclude] without mutating
/// [schematic].
({TheveninAcResult? result, String? errorTitle, String? errorMessage})
solveTheveninAcPreview({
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
  if (result.acQueryAnswers.isNotEmpty) {
    final ans = result.acQueryAnswers.first;
    if (ans is AcTheveninAnswer) {
      return (result: ans.result, errorTitle: null, errorMessage: null);
    }
  }
  return (
    result: null,
    errorTitle: result.errorTitle ?? 'خطا در محاسبه معادل تونن AC',
    errorMessage: result.errorMessage,
  );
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
