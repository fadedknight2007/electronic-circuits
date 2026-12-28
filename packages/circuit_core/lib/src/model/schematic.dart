import 'json_helpers.dart';
import 'netlist.dart';

enum PartType {
  r('R', ControlKind.none, 2),
  v('V', ControlKind.none, 2),
  i('I', ControlKind.none, 2),
  vcvs('VCVS', ControlKind.voltage, 2),
  vccs('VCCS', ControlKind.voltage, 2),
  ccvs('CCVS', ControlKind.current, 2),
  cccs('CCCS', ControlKind.current, 2),
  gnd('GND', ControlKind.none, 1);

  const PartType(this.jsonName, this.controlKind, this.pinCount);

  final String jsonName;
  final ControlKind controlKind;
  final int pinCount;

  static PartType fromJson(Object? value) {
    if (value is String) {
      for (final type in PartType.values) {
        if (type.jsonName == value) {
          return type;
        }
      }
    }
    throw FormatException('Unknown part "type": $value.');
  }

  ElementType toElementType() {
    switch (this) {
      case PartType.r:
        return ElementType.r;
      case PartType.v:
        return ElementType.v;
      case PartType.i:
        return ElementType.i;
      case PartType.vcvs:
        return ElementType.vcvs;
      case PartType.vccs:
        return ElementType.vccs;
      case PartType.ccvs:
        return ElementType.ccvs;
      case PartType.cccs:
        return ElementType.cccs;
      case PartType.gnd:
        throw StateError('PartType.gnd does not map to a netlist ElementType.');
    }
  }

  String toJson() => jsonName;
}

class GridPoint {
  const GridPoint(this.x, this.y);

  factory GridPoint.fromJson(Object? json) => _parsePoint(json, 'point');

  final int x;
  final int y;

  List<int> toJson() => [x, y];

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is GridPoint && other.x == x && other.y == y;
  }

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => '[$x, $y]';
}

class SchematicControl {
  SchematicControl.voltage(List<GridPoint> points)
      : voltage = List<GridPoint>.unmodifiable(_validateVoltagePoints(points)),
        current = null;

  SchematicControl.current(String elementId)
      : voltage = null,
        current = requireNonEmptyString(elementId, 'control.current');

  factory SchematicControl.fromJson(Object? json) {
    final map = requireMap(json, 'control');
    final hasVoltage = map.containsKey('voltage');
    final hasCurrent = map.containsKey('current');
    if (hasVoltage == hasCurrent) {
      throw FormatException(
        'Field "control" must specify exactly one of "voltage" or "current".',
      );
    }
    if (hasVoltage) {
      final rawPoints = requireList(map['voltage'], 'control.voltage');
      if (rawPoints.length != 2) {
        throw FormatException(
          'Field "control.voltage" must have exactly 2 points.',
        );
      }
      return SchematicControl.voltage([
        _parsePoint(rawPoints[0], 'control.voltage'),
        _parsePoint(rawPoints[1], 'control.voltage'),
      ]);
    }
    return SchematicControl.current(
      requireNonEmptyString(map['current'], 'control.current'),
    );
  }

  final List<GridPoint>? voltage;
  final String? current;

  bool get isVoltage => voltage != null;
  bool get isCurrent => current != null;

  Map<String, Object?> toJson() {
    if (voltage != null) {
      return {
        'voltage': voltage!.map((point) => point.toJson()).toList(),
      };
    }
    return {'current': current!};
  }

  static List<GridPoint> _validateVoltagePoints(List<GridPoint> points) {
    if (points.length != 2) {
      throw FormatException(
        'Field "control.voltage" must have exactly 2 points.',
      );
    }
    return points;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! SchematicControl) {
      return false;
    }
    if (voltage != null && other.voltage != null) {
      return listEquals(voltage!, other.voltage!);
    }
    return voltage == null && other.voltage == null && current == other.current;
  }

  @override
  int get hashCode => voltage != null
      ? Object.hash('v', Object.hashAll(voltage!))
      : Object.hash('i', current);

  @override
  String toString() => voltage != null
      ? 'SchematicControl.voltage($voltage)'
      : 'SchematicControl.current($current)';
}

GridPoint _parsePoint(Object? value, String field) {
  final list = requireList(value, field);
  if (list.length != 2) {
    throw FormatException('Field "$field" points must have exactly 2 entries.');
  }
  return GridPoint(
    requireExactInt(list[0], field),
    requireExactInt(list[1], field),
  );
}

double? _validatePartValue(PartType type, double? value, String id) {
  if (type == PartType.gnd) {
    if (value != null) {
      throw FormatException('Field "value" is not allowed for GND part "$id".');
    }
    return null;
  }
  if (value == null) {
    throw FormatException('Missing required field "value" for part "$id".');
  }
  final finite = validateFiniteDouble(value, 'value');
  if (type == PartType.r && finite <= 0.0) {
    throw FormatException('Field "value" must be > 0 for resistor "$id".');
  }
  return finite;
}

SchematicControl? _validatePartControl(
  PartType type,
  SchematicControl? control,
  String id,
) {
  switch (type.controlKind) {
    case ControlKind.none:
      if (control != null) {
        throw FormatException(
          'Field "control" is not allowed for part "$id" '
          'of type "${type.jsonName}".',
        );
      }
      return null;
    case ControlKind.voltage:
      if (control == null || !control.isVoltage) {
        throw FormatException(
          'Field "control" must specify "voltage" for part "$id" '
          'of type "${type.jsonName}".',
        );
      }
      return control;
    case ControlKind.current:
      if (control == null || !control.isCurrent) {
        throw FormatException(
          'Field "control" must specify "current" for part "$id" '
          'of type "${type.jsonName}".',
        );
      }
      return control;
  }
}

double _validateConfidence(double confidence) {
  final finite = validateFiniteDouble(confidence, 'confidence');
  if (finite < 0.0 || finite > 1.0) {
    throw FormatException('Field "confidence" must be between 0 and 1.');
  }
  return finite;
}

class SchematicPart {
  SchematicPart({
    required String id,
    required this.type,
    required List<GridPoint> pins,
    double? value,
    SchematicControl? control,
    double confidence = 1.0,
  })  : id = requireNonEmptyString(id, 'id'),
        pins = List<GridPoint>.unmodifiable(_validatePins(type, pins)),
        value = _validatePartValue(
          type,
          value,
          requireNonEmptyString(id, 'id'),
        ),
        control = _validatePartControl(
          type,
          control,
          requireNonEmptyString(id, 'id'),
        ),
        confidence = _validateConfidence(confidence);

  factory SchematicPart.fromJson(Object? json) {
    final map = requireMap(json, 'part');
    final id = requireNonEmptyString(requireField(map, 'id'), 'id');
    final type = PartType.fromJson(requireField(map, 'type'));
    final rawPins = requireList(requireField(map, 'pins'), 'pins');
    if (rawPins.length != type.pinCount) {
      throw FormatException(
        'Field "pins" must have exactly ${type.pinCount} '
        '${type.pinCount == 1 ? 'entry' : 'entries'} '
        'for type "${type.jsonName}".',
      );
    }
    final pins = rawPins.map((pin) => _parsePoint(pin, 'pins')).toList();
    final double? value;
    if (type == PartType.gnd) {
      if (map.containsKey('value') && map['value'] != null) {
        throw FormatException(
          'Field "value" is not allowed for GND part "$id".',
        );
      }
      value = null;
    } else {
      value = requireFiniteDouble(requireField(map, 'value'), 'value');
    }
    final rawControl = map['control'];
    final control =
        rawControl == null ? null : SchematicControl.fromJson(rawControl);
    final confidence = map.containsKey('confidence')
        ? requireFiniteDouble(map['confidence'], 'confidence')
        : 1.0;
    return SchematicPart(
      id: id,
      type: type,
      pins: pins,
      value: value,
      control: control,
      confidence: confidence,
    );
  }

  final String id;
  final PartType type;
  final List<GridPoint> pins;
  final double? value;
  final SchematicControl? control;
  final double confidence;

  Map<String, Object?> toJson() {
    final json = <String, Object?>{
      'id': id,
      'type': type.toJson(),
      'pins': pins.map((pin) => pin.toJson()).toList(),
      if (value != null) 'value': value,
      'confidence': confidence,
    };
    if (control != null) {
      json['control'] = control!.toJson();
    }
    return json;
  }

  static List<GridPoint> _validatePins(PartType type, List<GridPoint> pins) {
    if (pins.length != type.pinCount) {
      throw FormatException(
        'Field "pins" must have exactly ${type.pinCount} '
        '${type.pinCount == 1 ? 'entry' : 'entries'} '
        'for type "${type.jsonName}".',
      );
    }
    return pins;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is SchematicPart &&
        other.id == id &&
        other.type == type &&
        listEquals(other.pins, pins) &&
        other.value == value &&
        other.control == control &&
        other.confidence == confidence;
  }

  @override
  int get hashCode =>
      Object.hash(id, type, Object.hashAll(pins), value, control, confidence);

  @override
  String toString() =>
      'SchematicPart(id: $id, type: ${type.jsonName}, pins: $pins, '
      'value: $value, control: $control, confidence: $confidence)';
}

class Schematic {
  Schematic({
    required int version,
    required List<SchematicPart> parts,
    required List<List<GridPoint>> wires,
  })  : version = validateVersion(version),
        parts = List<SchematicPart>.unmodifiable(_validateParts(parts)),
        wires = List<List<GridPoint>>.unmodifiable(
          wires.map((wire) => List<GridPoint>.unmodifiable(wire)),
        );

  factory Schematic.fromJson(Object? json) {
    final map = requireMap(json, 'schematic');
    final version = requireVersion(requireField(map, 'version'));
    final rawParts = requireList(requireField(map, 'parts'), 'parts');
    final parts = rawParts.map(SchematicPart.fromJson).toList();
    final rawWires = requireList(requireField(map, 'wires'), 'wires');
    final wires = rawWires.map((rawWire) {
      final rawPoints = requireList(rawWire, 'wires');
      return rawPoints
          .map((rawPoint) => _parsePoint(rawPoint, 'wires'))
          .toList();
    }).toList();
    return Schematic(version: version, parts: parts, wires: wires);
  }

  final int version;
  final List<SchematicPart> parts;
  final List<List<GridPoint>> wires;

  Map<String, Object?> toJson() => {
        'version': version,
        'parts': parts.map((part) => part.toJson()).toList(),
        'wires': wires
            .map((wire) => wire.map((point) => point.toJson()).toList())
            .toList(),
      };

  static List<SchematicPart> _validateParts(List<SchematicPart> parts) {
    final seen = <String>{};
    final elementIds = <String>{};
    for (final part in parts) {
      if (!seen.add(part.id)) {
        throw FormatException('Duplicate part "id": "${part.id}".');
      }
      if (part.type != PartType.gnd) {
        elementIds.add(part.id);
      }
    }
    for (final part in parts) {
      final control = part.control;
      if (control != null && control.isCurrent) {
        final ref = control.current!;
        if (!elementIds.contains(ref)) {
          throw FormatException(
            'Unknown "control" current reference "$ref" '
            'in part "${part.id}".',
          );
        }
      }
    }
    return parts;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! Schematic ||
        other.version != version ||
        !listEquals(other.parts, parts) ||
        other.wires.length != wires.length) {
      return false;
    }
    for (var i = 0; i < wires.length; i++) {
      if (!listEquals(other.wires[i], wires[i])) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        version,
        Object.hashAll(parts),
        Object.hashAll(wires.map(Object.hashAll)),
      );

  @override
  String toString() =>
      'Schematic(version: $version, parts: $parts, wires: $wires)';
}
