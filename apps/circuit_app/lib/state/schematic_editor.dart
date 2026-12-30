import 'dart:convert';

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
          if (part.type != PartType.gnd && part.type.pinNames.length >= 2) {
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
          if (part.type != PartType.gnd) {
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
    if (type == PartType.gnd) {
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
    );

    return (
      schematic: Schematic(
        version: 2,
        parts: [...schematic.parts, part],
        wires: schematic.wires,
        queries: schematic.queries,
      ),
      part: part,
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
      throw FormatException(
        'المان "$partId" در پرسش‌های مدار استفاده می‌شود.',
      );
    }
    return Schematic(
      version: 2,
      parts: schematic.parts.where((p) => p.id != partId).toList(),
      wires: schematic.wires,
      queries: schematic.queries,
    );
  }

  /// Removes [partId] together with any dependent sources and queries that
  /// reference it (transitively), keeping the resulting [Schematic] valid.
  static Schematic removePartCascade(Schematic schematic, String partId) {
    final removed = _collectCascadedPartIds(schematic, partId);
    return Schematic(
      version: 2,
      parts: schematic.parts.where((p) => !removed.contains(p.id)).toList(),
      wires: schematic.wires,
      queries:
          schematic.queries.where((q) => !_queryReferencesAny(q, removed)).toList(),
    );
  }

  static Schematic updatePart(Schematic schematic, SchematicPart updated) {
    return Schematic(
      version: 2,
      parts: [
        for (final p in schematic.parts)
          if (p.id == updated.id) updated else p,
      ],
      wires: schematic.wires,
      queries: schematic.queries,
    );
  }

  static Schematic swapPartPins(Schematic schematic, String partId) {
    return Schematic(
      version: 2,
      parts: [
        for (final p in schematic.parts)
          if (p.id == partId && p.type.pinCount == 2)
            SchematicPart(
              id: p.id,
              type: p.type,
              pins: [p.pins[1], p.pins[0]],
              value: p.value,
              control: p.control,
              confidence: p.confidence,
            )
          else
            p,
      ],
      wires: schematic.wires,
      queries: schematic.queries,
    );
  }

  static Schematic addWire(Schematic schematic, List<GridPoint> path) {
    if (path.length < 2) return schematic;
    return Schematic(
      version: 2,
      parts: schematic.parts,
      wires: [...schematic.wires, path],
      queries: schematic.queries,
    );
  }

  static Schematic removeWireAt(Schematic schematic, int index) {
    if (index < 0 || index >= schematic.wires.length) return schematic;
    final next = List<List<GridPoint>>.from(schematic.wires)..removeAt(index);
    return Schematic(
      version: 2,
      parts: schematic.parts,
      wires: next,
      queries: schematic.queries,
    );
  }

  static Schematic addQuery(Schematic schematic, SchematicQuery query) {
    return Schematic(
      version: 2,
      parts: schematic.parts,
      wires: schematic.wires,
      queries: [...schematic.queries, query],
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
      version: 2,
      parts: schematic.parts,
      wires: schematic.wires,
      queries: next,
    );
  }

  static Schematic removeQueryAt(Schematic schematic, int index) {
    if (index < 0 || index >= schematic.queries.length) return schematic;
    final next = List<SchematicQuery>.from(schematic.queries)..removeAt(index);
    return Schematic(
      version: 2,
      parts: schematic.parts,
      wires: schematic.wires,
      queries: next,
    );
  }

  static Schematic replaceQueries(
    Schematic schematic,
    List<SchematicQuery> queries,
  ) {
    return Schematic(
      version: 2,
      parts: schematic.parts,
      wires: schematic.wires,
      queries: queries,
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
