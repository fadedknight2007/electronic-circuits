import 'dart:convert';

import 'package:circuit_core/circuit_core.dart';

/// Pure immutable edit operations for [Schematic] objects.
class SchematicEditor {
  const SchematicEditor._();

  static Schematic empty() => Schematic(
        version: 1,
        parts: const [],
        wires: const [],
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
    List<GridPoint> pins,
  ) {
    switch (type.controlKind) {
      case ControlKind.none:
        return null;
      case ControlKind.voltage:
        for (final part in schematic.parts) {
          if (part.type == PartType.r && part.pins.length == 2) {
            return SchematicControl.voltage(part.pins);
          }
        }
        return SchematicControl.voltage(pins);
      case ControlKind.current:
        for (final part in schematic.parts) {
          if (part.type != PartType.gnd) {
            return SchematicControl.current(part.id);
          }
        }
        return null;
    }
  }

  /// Creates a new part with sensible defaults and adds it to [schematic].
  /// Throws [FormatException] if a current-controlled source has no existing
  /// element to reference.
  static ({Schematic schematic, SchematicPart part}) addPart(
    Schematic schematic, {
    required PartType type,
    required List<GridPoint> pins,
    double? value,
    SchematicControl? control,
  }) {
    final id = generatePartId(schematic, type);
    final resolvedControl = control ?? defaultControl(schematic, type, pins);
    if (type.controlKind == ControlKind.current && resolvedControl == null) {
      throw const FormatException(
        'برای قرار دادن منبع وابسته به جریان، ابتدا حداقل یک المان مرجع در مدار اضافه کنید.',
      );
    }

    final part = SchematicPart(
      id: id,
      type: type,
      pins: pins,
      value: type == PartType.gnd ? null : (value ?? defaultValue(type)),
      control: resolvedControl,
    );

    return (
      schematic: Schematic(
        version: schematic.version,
        parts: [...schematic.parts, part],
        wires: schematic.wires,
      ),
      part: part,
    );
  }

  /// Removes [partId] from [schematic]. Throws [FormatException] if another
  /// dependent source references [partId]'s current.
  static Schematic removePart(Schematic schematic, String partId) {
    final dependents = schematic.parts
        .where((p) => p.control?.current == partId)
        .map((p) => p.id)
        .toList();
    if (dependents.isNotEmpty) {
      throw FormatException(
        'المان "$partId" توسط منبع وابسته (${dependents.join(', ')}) استفاده می‌شود. ابتدا کنترل آن را تغییر دهید یا حذفش کنید.',
      );
    }
    return Schematic(
      version: schematic.version,
      parts: schematic.parts.where((p) => p.id != partId).toList(),
      wires: schematic.wires,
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
    );
  }

  static Schematic swapPartPins(Schematic schematic, String partId) {
    return Schematic(
      version: schematic.version,
      parts: [
        for (final p in schematic.parts)
          if (p.id == partId && p.pins.length == 2)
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
    );
  }

  static Schematic addWire(Schematic schematic, List<GridPoint> path) {
    if (path.length < 2) return schematic;
    return Schematic(
      version: schematic.version,
      parts: schematic.parts,
      wires: [...schematic.wires, path],
    );
  }

  static Schematic removeWireAt(Schematic schematic, int index) {
    if (index < 0 || index >= schematic.wires.length) return schematic;
    final next = List<List<GridPoint>>.from(schematic.wires)..removeAt(index);
    return Schematic(
      version: schematic.version,
      parts: schematic.parts,
      wires: next,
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
