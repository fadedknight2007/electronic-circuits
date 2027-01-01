import 'dart:convert';
import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';

/// Describes all dependent sources and queries affected if a part is deleted.
class DeletionImpact {
  const DeletionImpact({
    required this.partId,
    required this.dependentPartIds,
    required this.affectedQueries,
  });

  final String partId;
  final List<String> dependentPartIds;
  final List<SchematicQuery> affectedQueries;

  bool get hasReferences =>
      dependentPartIds.isNotEmpty || affectedQueries.isNotEmpty;
}

/// Pure immutable edit operations for v2 [Schematic] objects.
class SchematicEditor {
  const SchematicEditor._();

  static Schematic empty() => Schematic(
    version: 2,
    parts: const [],
    wires: const [],
    queries: const [],
  );

  static String idPrefix(PartType type) {
    switch (type) {
      case PartType.r:
        return 'R';
      case PartType.v:
        return 'V';
      case PartType.i:
        return 'I';
      case PartType.vcvs:
        return 'E';
      case PartType.vccs:
        return 'G';
      case PartType.ccvs:
        return 'H';
      case PartType.cccs:
        return 'F';
      case PartType.opamp:
        return 'U';
      case PartType.c:
        return 'C';
      case PartType.l:
        return 'L';
      case PartType.gnd:
        return 'GND';
    }
  }

  static String generatePartId(Schematic schematic, PartType type) {
    final prefix = idPrefix(type);
    final used = {for (final p in schematic.parts) p.id};
    var idx = 1;
    while (used.contains('$prefix$idx')) {
      idx++;
    }
    return '$prefix$idx';
  }

  static double? defaultValue(PartType type) {
    switch (type) {
      case PartType.r:
        return 1000;
      case PartType.v:
        return 5;
      case PartType.i:
        return 0.005;
      case PartType.vcvs:
        return 2;
      case PartType.vccs:
        return 0.002;
      case PartType.ccvs:
        return 1000;
      case PartType.cccs:
        return 2;
      case PartType.opamp:
        return null;
      case PartType.c:
        return 1e-6;
      case PartType.l:
        return 1e-3;
      case PartType.gnd:
        return null;
    }
  }

  static SchematicControl? defaultControl(
    Schematic schematic,
    PartType type,
    String newPartId,
  ) {
    switch (type.controlKind) {
      case ControlKind.none:
        return null;
      case ControlKind.voltage:
        for (final part in schematic.parts) {
          if (part.type != PartType.gnd &&
              part.type != PartType.opamp &&
              part.type.pinNames.length >= 2) {
            return SchematicControl.voltage([
              PinRef(part: part.id, pin: part.type.pinNames[0]),
              PinRef(part: part.id, pin: part.type.pinNames[1]),
            ]);
          }
        }
        final names = type.pinNames;
        return SchematicControl.voltage([
          PinRef(part: newPartId, pin: names[0]),
          PinRef(part: newPartId, pin: names[1]),
        ]);
      case ControlKind.current:
        for (final part in schematic.parts) {
          if (part.type != PartType.gnd && part.type != PartType.opamp) {
            return SchematicControl.current(part.id);
          }
        }
        return null;
    }
  }

  /// Creates a new v2 part with sensible defaults and adds it to [schematic].
  static ({Schematic schematic, SchematicPart part}) addPart(
    Schematic schematic, {
    required PartType type,
    required List<GridPoint> pins,
    double? value,
    SchematicControl? control,
    AcSource? ac,
    bool allowNullValue = false,
  }) {
    final id = generatePartId(schematic, type);
    final resolvedControl = control ?? defaultControl(schematic, type, id);
    if (type.controlKind == ControlKind.current && resolvedControl == null) {
      throw const FormatException(
        'برای قرار دادن منبع وابسته به جریان، ابتدا حداقل یک المان مرجع در مدار اضافه کنید.',
      );
    }

    final double? resolvedValue;
    if (!type.hasValue || ac != null) {
      resolvedValue = null;
    } else if (value != null) {
      resolvedValue = value;
    } else if (allowNullValue) {
      resolvedValue = null;
    } else {
      resolvedValue = defaultValue(type);
    }

    final part = SchematicPart(
      id: id,
      type: type,
      pins: pins,
      value: resolvedValue,
      control: resolvedControl,
      ac: ac,
    );

    return (
      schematic: Schematic(
        version: schematic.version,
        parts: [...schematic.parts, part],
        wires: schematic.wires,
        queries: schematic.queries,
        acFrequency: (ac != null && schematic.acFrequency == null)
            ? AcFrequency(value: 50.0, unit: AcFrequencyUnit.hz)
            : schematic.acFrequency,
      ),
      part: part,
    );
  }

  /// Sets or clears the circuit-level AC frequency immutably.
  static Schematic setAcFrequency(
    Schematic schematic,
    AcFrequency? frequency,
  ) {
    return Schematic(
      version: effectiveVersionFor(schematic.parts, frequency),
      parts: schematic.parts,
      wires: schematic.wires,
      queries: schematic.queries,
      acFrequency: frequency,
    );
  }

  static int effectiveVersionFor(
    List<SchematicPart> parts,
    AcFrequency? acFrequency,
  ) =>
      (acFrequency != null || parts.any((p) => p.ac != null))
          ? acVersion
          : supportedVersion;

  /// Splits and trims any wire segments collinear with and overlapping the open
  /// interval between the two pins of [partId] so a newly placed two-pin part
  /// is not shorted by an underlying wire.
  ///
  /// Does nothing for GND, diagonal parts, missing parts, or when no wire
  /// overlaps the open span. If another part's pin or a connecting
  /// non-collinear wire lies inside the open span (following `toNetlist`
  /// semantics), cuts nothing and returns `blockedByJunction: true`.
  static ({Schematic schematic, bool blockedByJunction}) cutWiresUnderPart(
    Schematic schematic,
    String partId,
  ) {
    SchematicPart? part;
    for (final p in schematic.parts) {
      if (p.id == partId) {
        part = p;
        break;
      }
    }
    if (part == null || part.type == PartType.gnd || part.pins.length != 2) {
      return (schematic: schematic, blockedByJunction: false);
    }

    final p0 = part.pins[0];
    final p1 = part.pins[1];
    if (p0 == p1) {
      return (schematic: schematic, blockedByJunction: false);
    }
    final isHorizontal = p0.y == p1.y;
    final isVertical = p0.x == p1.x;
    if (!isHorizontal && !isVertical) {
      return (schematic: schematic, blockedByJunction: false);
    }

    final lineCoord = isHorizontal ? p0.y : p0.x;
    final lo = isHorizontal ? math.min(p0.x, p1.x) : math.min(p0.y, p1.y);
    final hi = isHorizontal ? math.max(p0.x, p1.x) : math.max(p0.y, p1.y);

    GridPoint makePt(int t) =>
        isHorizontal ? GridPoint(t, lineCoord) : GridPoint(lineCoord, t);

    bool inOpenSpan(GridPoint pt) {
      final coord = isHorizontal ? pt.y : pt.x;
      final t = isHorizontal ? pt.x : pt.y;
      return coord == lineCoord && t > lo && t < hi;
    }

    bool isCollinearOverlapping(GridPoint a, GridPoint b) {
      final aCoord = isHorizontal ? a.y : a.x;
      final bCoord = isHorizontal ? b.y : b.x;
      if (aCoord != lineCoord || bCoord != lineCoord) return false;
      final segLo = isHorizontal ? math.min(a.x, b.x) : math.min(a.y, b.y);
      final segHi = isHorizontal ? math.max(a.x, b.x) : math.max(a.y, b.y);
      return segLo < hi && segHi > lo;
    }

    // 1. Check whether any wire segment is collinear with and overlaps (lo, hi).
    var hasOverlap = false;
    for (final wire in schematic.wires) {
      for (var i = 0; i < wire.length - 1; i++) {
        if (isCollinearOverlapping(wire[i], wire[i + 1])) {
          hasOverlap = true;
          break;
        }
      }
      if (hasOverlap) break;
    }
    if (!hasOverlap) {
      return (schematic: schematic, blockedByJunction: false);
    }

    // 2. Junction check inside the open span (lo, hi), following toNetlist:
    //    - Any other part's pin inside the open span.
    //    - Any non-collinear wire segment touching a registered point (vertex
    //      or pin) inside the open span.
    final registeredInSpan = <GridPoint>{};
    for (final other in schematic.parts) {
      if (other.id == partId) continue;
      for (final pin in other.pins) {
        if (inOpenSpan(pin)) {
          return (schematic: schematic, blockedByJunction: true);
        }
      }
    }
    for (final wire in schematic.wires) {
      for (final vertex in wire) {
        if (inOpenSpan(vertex)) {
          registeredInSpan.add(vertex);
        }
      }
    }

    bool pointOnOrthoSeg(GridPoint pt, GridPoint a, GridPoint b) {
      if (a.y == b.y && pt.y == a.y) {
        return pt.x >= math.min(a.x, b.x) && pt.x <= math.max(a.x, b.x);
      }
      if (a.x == b.x && pt.x == a.x) {
        return pt.y >= math.min(a.y, b.y) && pt.y <= math.max(a.y, b.y);
      }
      return false;
    }

    for (final wire in schematic.wires) {
      for (var i = 0; i < wire.length - 1; i++) {
        final a = wire[i];
        final b = wire[i + 1];
        final aCoord = isHorizontal ? a.y : a.x;
        final bCoord = isHorizontal ? b.y : b.x;
        final isCollinear = aCoord == lineCoord && bCoord == lineCoord;
        if (isCollinear) continue;

        if (inOpenSpan(a) || inOpenSpan(b)) {
          return (schematic: schematic, blockedByJunction: true);
        }
        for (final pt in registeredInSpan) {
          if (pointOnOrthoSeg(pt, a, b)) {
            return (schematic: schematic, blockedByJunction: true);
          }
        }
      }
    }

    // 3. Subtract the open span (lo, hi) from every collinear overlapping
    //    segment while preserving polyline attachments and wire order.
    List<GridPoint> cleanPiece(List<GridPoint> raw) {
      final out = <GridPoint>[];
      for (final pt in raw) {
        if (out.isEmpty || out.last != pt) {
          out.add(pt);
        }
      }
      return out;
    }

    final nextWires = <List<GridPoint>>[];
    for (final wire in schematic.wires) {
      if (wire.length < 2) continue;

      final pieces = <List<GridPoint>>[];
      var current = <GridPoint>[];

      void flushCurrent() {
        final cleaned = cleanPiece(current);
        if (cleaned.length >= 2) {
          pieces.add(cleaned);
        }
        current = <GridPoint>[];
      }

      for (var i = 0; i < wire.length - 1; i++) {
        final a = wire[i];
        final b = wire[i + 1];
        if (a == b) continue;

        if (!isCollinearOverlapping(a, b)) {
          if (current.isEmpty) {
            current.add(a);
          } else if (current.last != a) {
            flushCurrent();
            current.add(a);
          }
          current.add(b);
          continue;
        }

        final aT = isHorizontal ? a.x : a.y;
        final bT = isHorizontal ? b.x : b.y;

        if (aT < lo) {
          if (current.isEmpty) {
            current.add(a);
          } else if (current.last != a) {
            flushCurrent();
            current.add(a);
          }
          current.add(makePt(lo));
          flushCurrent();
        } else if (aT > hi) {
          if (current.isEmpty) {
            current.add(a);
          } else if (current.last != a) {
            flushCurrent();
            current.add(a);
          }
          current.add(makePt(hi));
          flushCurrent();
        } else {
          flushCurrent();
        }

        if (bT < lo) {
          current = <GridPoint>[makePt(lo), b];
        } else if (bT > hi) {
          current = <GridPoint>[makePt(hi), b];
        }
      }
      flushCurrent();

      for (final piece in pieces) {
        nextWires.add(piece);
      }
    }

    return (
      schematic: Schematic(
        version: schematic.version,
        parts: schematic.parts,
        wires: nextWires,
        queries: schematic.queries,
        acFrequency: schematic.acFrequency,
      ),
      blockedByJunction: false,
    );
  }

  static bool _controlReferencesAny(
    SchematicControl? control,
    Set<String> removedIds,
  ) {
    if (control == null) return false;
    if (control.isCurrent) {
      return removedIds.contains(control.current!);
    }
    return control.voltage!.any((ref) => removedIds.contains(ref.part));
  }

  static bool _queryReferencesAny(
    SchematicQuery query,
    Set<String> removedIds,
  ) {
    switch (query) {
      case SchematicVoltageQuery(:final between):
        return between.any((ref) => removedIds.contains(ref.part));
      case SchematicCurrentQuery(:final element):
        return removedIds.contains(element);
      case SchematicPowerQuery(:final element):
        return removedIds.contains(element);
      case SchematicTheveninQuery(:final port, :final exclude):
        return port.any((ref) => removedIds.contains(ref.part)) ||
            exclude.any(removedIds.contains);
      case SchematicNortonQuery(:final port, :final exclude):
        return port.any((ref) => removedIds.contains(ref.part)) ||
            exclude.any(removedIds.contains);
    }
  }

  static Set<String> _collectCascadedPartIds(
    Schematic schematic,
    String rootPartId,
  ) {
    final removed = <String>{rootPartId};
    var changed = true;
    while (changed) {
      changed = false;
      for (final part in schematic.parts) {
        if (removed.contains(part.id)) continue;
        if (_controlReferencesAny(part.control, removed)) {
          removed.add(part.id);
          changed = true;
        }
      }
    }
    return removed;
  }

  /// Reports all dependent sources and queries affected by deleting [partId].
  static DeletionImpact analyzeDeletion(Schematic schematic, String partId) {
    final removed = _collectCascadedPartIds(schematic, partId);
    final dependents = <String>[
      for (final part in schematic.parts)
        if (part.id != partId && removed.contains(part.id)) part.id,
    ];
    final queries = <SchematicQuery>[
      for (final q in schematic.queries)
        if (_queryReferencesAny(q, removed)) q,
    ];
    return DeletionImpact(
      partId: partId,
      dependentPartIds: dependents,
      affectedQueries: queries,
    );
  }

  /// Removes [partId] strictly; throws [FormatException] if any control or
  /// query references it.
  static Schematic removePart(Schematic schematic, String partId) {
    final impact = analyzeDeletion(schematic, partId);
    if (impact.dependentPartIds.isNotEmpty) {
      throw FormatException(
        'المان "$partId" توسط منبع وابسته (${impact.dependentPartIds.join(', ')}) استفاده می‌شود.',
      );
    }
    if (impact.affectedQueries.isNotEmpty) {
      throw FormatException('المان "$partId" در پرسش‌های مدار استفاده می‌شود.');
    }
    return Schematic(
      version: schematic.version,
      parts: schematic.parts.where((p) => p.id != partId).toList(),
      wires: schematic.wires,
      queries: schematic.queries,
      acFrequency: schematic.acFrequency,
    );
  }

  /// Removes [partId] together with any dependent sources and queries that
  /// reference it (transitively), keeping the resulting [Schematic] valid.
  static Schematic removePartCascade(Schematic schematic, String partId) {
    final removed = _collectCascadedPartIds(schematic, partId);
    return Schematic(
      version: schematic.version,
      parts: schematic.parts.where((p) => !removed.contains(p.id)).toList(),
      wires: schematic.wires,
      queries: schematic.queries
          .where((q) => !_queryReferencesAny(q, removed))
          .toList(),
      acFrequency: schematic.acFrequency,
    );
  }

  static Schematic updatePart(Schematic schematic, SchematicPart updated) {
    return Schematic(
      version: schematic.version,
      parts: [
        for (final p in schematic.parts)
          if (p.id == updated.id) updated else p,
      ],
      wires: schematic.wires,
      queries: schematic.queries,
      acFrequency: schematic.acFrequency,
    );
  }

  /// Places an ideal op-amp centered at [c] with `−` on top and `out` pointing
  /// right: `inp = c + (-1, 1)`, `inn = c + (-1, -1)`, `out = c + (1, 0)`.
  static ({Schematic schematic, SchematicPart part}) placeOpamp(
    Schematic schematic,
    GridPoint c,
  ) {
    return addPart(
      schematic,
      type: PartType.opamp,
      pins: [
        GridPoint(c.x - 1, c.y + 1),
        GridPoint(c.x - 1, c.y - 1),
        GridPoint(c.x + 1, c.y),
      ],
    );
  }

  /// Rotates an op-amp 90 degrees clockwise around the exact centre
  /// `(inp + inn + 2 * out) / 4` when divisible by 4 in both axes; otherwise
  /// rotates around its `out` pin so four rotations always return the original
  /// pin positions.
  static Schematic rotateOpamp(Schematic schematic, String partId) {
    return Schematic(
      version: schematic.version,
      parts: [
        for (final p in schematic.parts)
          if (p.id == partId && p.type == PartType.opamp)
            _rotatedOpampPart(p)
          else
            p,
      ],
      wires: schematic.wires,
      queries: schematic.queries,
      acFrequency: schematic.acFrequency,
    );
  }

  static SchematicPart _rotatedOpampPart(SchematicPart p) {
    final inp = p.pins[0];
    final inn = p.pins[1];
    final out = p.pins[2];
    final sumX = inp.x + inn.x + 2 * out.x;
    final sumY = inp.y + inn.y + 2 * out.y;
    final GridPoint center;
    if (sumX % 4 == 0 && sumY % 4 == 0) {
      center = GridPoint(sumX ~/ 4, sumY ~/ 4);
    } else {
      center = out;
    }

    GridPoint rot90Cw(GridPoint pt) {
      final dx = pt.x - center.x;
      final dy = pt.y - center.y;
      return GridPoint(center.x - dy, center.y + dx);
    }

    return SchematicPart(
      id: p.id,
      type: p.type,
      pins: [rot90Cw(inp), rot90Cw(inn), rot90Cw(out)],
      value: p.value,
      control: p.control,
      confidence: p.confidence,
    );
  }

  static Schematic swapPartPins(Schematic schematic, String partId) {
    return Schematic(
      version: schematic.version,
      parts: [
        for (final p in schematic.parts)
          if (p.id == partId && p.type == PartType.opamp)
            SchematicPart(
              id: p.id,
              type: p.type,
              pins: [p.pins[1], p.pins[0], p.pins[2]],
              value: p.value,
              control: p.control,
              ac: p.ac,
              confidence: p.confidence,
            )
          else if (p.id == partId && p.type.pinCount == 2)
            SchematicPart(
              id: p.id,
              type: p.type,
              pins: [p.pins[1], p.pins[0]],
              value: p.value,
              control: p.control,
              ac: p.ac,
              confidence: p.confidence,
            )
          else
            p,
      ],
      wires: schematic.wires,
      queries: schematic.queries,
      acFrequency: schematic.acFrequency,
    );
  }

  static Schematic addWire(Schematic schematic, List<GridPoint> path) {
    if (path.length < 2) return schematic;
    return Schematic(
      version: schematic.version,
      parts: schematic.parts,
      wires: [...schematic.wires, path],
      queries: schematic.queries,
      acFrequency: schematic.acFrequency,
    );
  }

  static Schematic removeWireAt(Schematic schematic, int index) {
    if (index < 0 || index >= schematic.wires.length) return schematic;
    final next = List<List<GridPoint>>.from(schematic.wires)..removeAt(index);
    return Schematic(
      version: schematic.version,
      parts: schematic.parts,
      wires: next,
      queries: schematic.queries,
      acFrequency: schematic.acFrequency,
    );
  }

  static Schematic addQuery(Schematic schematic, SchematicQuery query) {
    return Schematic(
      version: schematic.version,
      parts: schematic.parts,
      wires: schematic.wires,
      queries: [...schematic.queries, query],
      acFrequency: schematic.acFrequency,
    );
  }

  static Schematic updateQueryAt(
    Schematic schematic,
    int index,
    SchematicQuery query,
  ) {
    if (index < 0 || index >= schematic.queries.length) return schematic;
    final next = List<SchematicQuery>.from(schematic.queries);
    next[index] = query;
    return Schematic(
      version: schematic.version,
      parts: schematic.parts,
      wires: schematic.wires,
      queries: next,
      acFrequency: schematic.acFrequency,
    );
  }

  static Schematic removeQueryAt(Schematic schematic, int index) {
    if (index < 0 || index >= schematic.queries.length) return schematic;
    final next = List<SchematicQuery>.from(schematic.queries)..removeAt(index);
    return Schematic(
      version: schematic.version,
      parts: schematic.parts,
      wires: schematic.wires,
      queries: next,
      acFrequency: schematic.acFrequency,
    );
  }

  static Schematic replaceQueries(
    Schematic schematic,
    List<SchematicQuery> queries,
  ) {
    return Schematic(
      version: schematic.version,
      parts: schematic.parts,
      wires: schematic.wires,
      queries: queries,
      acFrequency: schematic.acFrequency,
    );
  }

  static String toPrettyJson(Schematic schematic) {
    const encoder = JsonEncoder.withIndent('  ');
    return encoder.convert(schematic.toJson());
  }

  static Schematic fromJsonString(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('متن JSON خالی است.');
    }
    final decoded = jsonDecode(trimmed);
    return Schematic.fromJson(decoded);
  }
}
