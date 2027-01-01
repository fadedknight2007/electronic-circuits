import '../netlist/connectivity.dart';
import 'json_helpers.dart';
import 'netlist.dart';
import 'query.dart';

/// Single source of truth for pin names and pin ordering per [PartType].
///
/// Pin count for every part type is derived from this table.
const Map<PartType, List<String>> partPinNames = {
  PartType.r: ['a', 'b'],
  PartType.v: ['a', 'b'],
  PartType.i: ['a', 'b'],
  PartType.vcvs: ['a', 'b'],
  PartType.vccs: ['a', 'b'],
  PartType.ccvs: ['a', 'b'],
  PartType.cccs: ['a', 'b'],
  PartType.gnd: ['g'],
  PartType.opamp: ['inp', 'inn', 'out'],
  PartType.c: ['a', 'b'],
  PartType.l: ['a', 'b'],
};

enum PartType {
  r('R', ControlKind.none),
  v('V', ControlKind.none),
  i('I', ControlKind.none),
  vcvs('VCVS', ControlKind.voltage),
  vccs('VCCS', ControlKind.voltage),
  ccvs('CCVS', ControlKind.current),
  cccs('CCCS', ControlKind.current),
  gnd('GND', ControlKind.none),
  opamp('OPAMP', ControlKind.none),
  c('C', ControlKind.none),
  l('L', ControlKind.none);

  const PartType(this.jsonName, this.controlKind);

  final String jsonName;
  final ControlKind controlKind;

  bool get hasValue => this != PartType.gnd && this != PartType.opamp;

  List<String> get pinNames => List<String>.unmodifiable(partPinNames[this]!);
  int get pinCount => partPinNames[this]!.length;

  int indexOfPin(String pin) => partPinNames[this]!.indexOf(pin);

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
      case PartType.opamp:
        return ElementType.opamp;
      case PartType.c:
        return ElementType.c;
      case PartType.l:
        return ElementType.l;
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

class PinRef {
  PinRef({
    required String part,
    required String pin,
  })  : part = validateId(part, 'part'),
        pin = requireNonEmptyString(pin, 'pin');

  factory PinRef.fromJson(Object? json, {String field = 'pinRef'}) {
    final map = requireMap(json, field);
    final part = requireValidId(requireField(map, 'part'), '$field.part');
    final pin = requireNonEmptyString(requireField(map, 'pin'), '$field.pin');
    return PinRef(part: part, pin: pin);
  }

  final String part;
  final String pin;

  Map<String, Object?> toJson() => {
        'part': part,
        'pin': pin,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PinRef && other.part == part && other.pin == pin);

  @override
  int get hashCode => Object.hash(part, pin);

  @override
  String toString() => '$part.$pin';
}

class SchematicControl {
  SchematicControl.voltage(List<PinRef> refs)
      : voltage = List<PinRef>.unmodifiable(_validateVoltageRefs(refs)),
        current = null;

  SchematicControl.current(String elementId)
      : voltage = null,
        current = validateId(elementId, 'control.current');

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
      final rawRefs = requireList(map['voltage'], 'control.voltage');
      if (rawRefs.length != 2) {
        throw FormatException(
          'Field "control.voltage" must have exactly 2 entries.',
        );
      }
      return SchematicControl.voltage([
        PinRef.fromJson(rawRefs[0], field: 'control.voltage'),
        PinRef.fromJson(rawRefs[1], field: 'control.voltage'),
      ]);
    }
    return SchematicControl.current(
      requireValidId(map['current'], 'control.current'),
    );
  }

  final List<PinRef>? voltage;
  final String? current;

  bool get isVoltage => voltage != null;
  bool get isCurrent => current != null;

  Map<String, Object?> toJson() {
    if (voltage != null) {
      return {
        'voltage': voltage!.map((ref) => ref.toJson()).toList(),
      };
    }
    return {'current': current!};
  }

  static List<PinRef> _validateVoltageRefs(List<PinRef> refs) {
    if (refs.length != 2) {
      throw FormatException(
        'Field "control.voltage" must have exactly 2 entries.',
      );
    }
    return refs;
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
  if (!type.hasValue) {
    if (value != null) {
      throw FormatException(
        'Field "value" is not allowed for ${type.jsonName} part "$id".',
      );
    }
    return null;
  }
  if (value == null) {
    return null;
  }
  final finite = validateFiniteDouble(value, 'value');
  if ((type == PartType.r || type == PartType.c || type == PartType.l) &&
      finite <= 0.0) {
    throw FormatException(
      'Field "value" must be > 0 for ${type.jsonName} part "$id".',
    );
  }
  return finite;
}

AcSource? _validatePartAc(
  PartType type,
  AcSource? ac,
  double? value,
  String id,
) {
  if (ac == null) {
    return null;
  }
  if (type != PartType.v && type != PartType.i) {
    throw FormatException(
      'Field "ac" is only allowed for V and I parts (got "${type.jsonName}" '
      'for "$id").',
    );
  }
  if (value != null) {
    throw FormatException(
      'Part "$id" cannot specify both "value" and "ac".',
    );
  }
  return ac;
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
      if (control == null) {
        return null;
      }
      if (!control.isVoltage) {
        throw FormatException(
          'Field "control" must specify "voltage" for part "$id" '
          'of type "${type.jsonName}".',
        );
      }
      return control;
    case ControlKind.current:
      if (control == null) {
        return null;
      }
      if (!control.isCurrent) {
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
    AcSource? ac,
    double confidence = 1.0,
  })  : id = validateId(id, 'id'),
        pins = List<GridPoint>.unmodifiable(_validatePins(type, pins)),
        value = _validatePartValue(
          type,
          value,
          validateId(id, 'id'),
        ),
        control = _validatePartControl(
          type,
          control,
          validateId(id, 'id'),
        ),
        ac = _validatePartAc(
          type,
          ac,
          value,
          validateId(id, 'id'),
        ),
        confidence = _validateConfidence(confidence);

  factory SchematicPart.fromJson(Object? json) {
    final map = requireMap(json, 'part');
    final id = requireValidId(requireField(map, 'id'), 'id');
    final type = PartType.fromJson(requireField(map, 'type'));
    final rawPins = requireList(requireField(map, 'pins'), 'pins');
    final expectedPins = type.pinCount;
    if (rawPins.length != expectedPins) {
      throw FormatException(
        'Field "pins" must have exactly $expectedPins '
        '${expectedPins == 1 ? 'entry' : 'entries'} '
        'for type "${type.jsonName}".',
      );
    }
    final pins = rawPins.map((pin) => _parsePoint(pin, 'pins')).toList();
    final hasAc = map.containsKey('ac') && map['ac'] != null;
    final hasValue = map.containsKey('value') && map['value'] != null;
    final AcSource? ac = hasAc ? AcSource.fromJson(map['ac']) : null;
    final double? value;
    if (!type.hasValue) {
      if (hasAc) {
        throw FormatException(
          'Field "ac" is not allowed for ${type.jsonName} part "$id".',
        );
      }
      if (hasValue) {
        throw FormatException(
          'Field "value" is not allowed for ${type.jsonName} part "$id".',
        );
      }
      value = null;
    } else if (hasAc) {
      if (hasValue) {
        throw FormatException(
          'Part "$id" cannot specify both "value" and "ac".',
        );
      }
      value = null;
    } else if (!hasValue) {
      value = null;
    } else {
      value = requireFiniteDouble(map['value'], 'value');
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
      ac: ac,
      confidence: confidence,
    );
  }

  final String id;
  final PartType type;
  final List<GridPoint> pins;
  final double? value;
  final SchematicControl? control;
  final AcSource? ac;
  final double confidence;

  /// Single source of truth for whether a part is missing its required value.
  bool get isMissingValue => type.hasValue && value == null && ac == null;

  Map<String, Object?> toJson() {
    final json = <String, Object?>{
      'id': id,
      'type': type.toJson(),
      'pins': pins.map((pin) => pin.toJson()).toList(),
      if (value != null) 'value': value,
      if (ac != null) 'ac': ac!.toJson(),
      'confidence': confidence,
    };
    if (control != null) {
      json['control'] = control!.toJson();
    }
    return json;
  }

  static List<GridPoint> _validatePins(PartType type, List<GridPoint> pins) {
    final expectedPins = type.pinCount;
    if (pins.length != expectedPins) {
      throw FormatException(
        'Field "pins" must have exactly $expectedPins '
        '${expectedPins == 1 ? 'entry' : 'entries'} '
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
        other.ac == ac &&
        other.confidence == confidence;
  }

  @override
  int get hashCode => Object.hash(
        id,
        type,
        Object.hashAll(pins),
        value,
        control,
        ac,
        confidence,
      );

  @override
  String toString() =>
      'SchematicPart(id: $id, type: ${type.jsonName}, pins: $pins, '
      'value: $value, control: $control, ac: $ac, confidence: $confidence)';
}

void _validatePinRef(
  PinRef ref,
  Map<String, SchematicPart> byId,
  String field,
) {
  final target = byId[ref.part];
  if (target == null) {
    throw FormatException(
      'Unknown part "${ref.part}" in "$field".',
    );
  }
  if (!partPinNames[target.type]!.contains(ref.pin)) {
    throw FormatException(
      'Unknown pin "${ref.pin}" for part "${ref.part}" '
      '(type "${target.type.jsonName}") in "$field".',
    );
  }
}

void _validateElementRef(
  String id,
  Set<String> elementIds,
  String field,
) {
  if (!elementIds.contains(id)) {
    throw FormatException(
      'Unknown element reference "$id" in "$field".',
    );
  }
}

class Schematic {
  Schematic({
    int version = supportedVersion,
    required List<SchematicPart> parts,
    required List<List<GridPoint>> wires,
    List<SchematicQuery> queries = const [],
    this.acFrequency,
  })  : version = _computeSchematicVersion(version, parts, acFrequency),
        parts = List<SchematicPart>.unmodifiable(
          _validatePartsAndQueries(parts, queries),
        ),
        wires = List<List<GridPoint>>.unmodifiable(
          wires.map((wire) => List<GridPoint>.unmodifiable(wire)),
        ),
        queries = List<SchematicQuery>.unmodifiable(queries);

  static int _computeSchematicVersion(
    int version,
    List<SchematicPart> parts,
    AcFrequency? acFrequency,
  ) {
    validateVersion(version);
    final hasAc = acFrequency != null || parts.any((p) => p.ac != null);
    return effectiveVersion(hasAc: hasAc);
  }

  factory Schematic.fromJson(Object? json) {
    final map = requireMap(json, 'schematic');
    final version = requireInputVersion(requireField(map, 'version'));
    final rawParts = requireList(requireField(map, 'parts'), 'parts');
    final rawWires = requireList(requireField(map, 'wires'), 'wires');
    final wires = rawWires.map((rawWire) {
      final rawPoints = requireList(rawWire, 'wires');
      return rawPoints
          .map((rawPoint) => _parsePoint(rawPoint, 'wires'))
          .toList();
    }).toList();

    if (version == 1) {
      if (map.containsKey('acFrequency') && map['acFrequency'] != null) {
        throw FormatException(
          'Field "acFrequency" is not allowed in version 1 schematics.',
        );
      }
      for (final rawPart in rawParts) {
        final partMap = requireMap(rawPart, 'part');
        if (partMap.containsKey('ac') && partMap['ac'] != null) {
          throw FormatException(
            'Field "ac" is not allowed in version 1 schematics.',
          );
        }
      }
      return _migrateSchematicV1(rawParts, wires);
    }

    final parts = rawParts.map(SchematicPart.fromJson).toList();
    final acFrequency = map['acFrequency'] == null
        ? null
        : AcFrequency.fromJson(map['acFrequency']);
    final queries = _parseSchematicQueries(map);
    return Schematic(
      version: effectiveVersion(
        hasAc: acFrequency != null || parts.any((p) => p.ac != null),
      ),
      parts: parts,
      wires: wires,
      queries: queries,
      acFrequency: acFrequency,
    );
  }

  final int version;
  final List<SchematicPart> parts;
  final List<List<GridPoint>> wires;
  final List<SchematicQuery> queries;
  final AcFrequency? acFrequency;

  /// IDs of value-bearing parts missing both `value` and `ac`, in part order.
  List<String> get missingValueIds => [
        for (final part in parts)
          if (part.isMissingValue) part.id,
      ];

  /// IDs of dependent sources whose control is `null`, in part order.
  List<String> get missingControlIds => [
        for (final part in parts)
          if (part.type.controlKind != ControlKind.none && part.control == null)
            part.id,
      ];

  Map<String, Object?> toJson() => {
        'version': version,
        if (acFrequency != null) 'acFrequency': acFrequency!.toJson(),
        'parts': parts.map((part) => part.toJson()).toList(),
        'wires': wires
            .map((wire) => wire.map((point) => point.toJson()).toList())
            .toList(),
        'queries': queries.map((q) => q.toJson()).toList(),
      };

  static List<SchematicQuery> _parseSchematicQueries(
    Map<String, Object?> map,
  ) {
    if (!map.containsKey('queries')) {
      return const [];
    }
    final rawQueries = requireList(map['queries'], 'queries');
    return [
      for (var i = 0; i < rawQueries.length; i++)
        SchematicQuery.fromJson(rawQueries[i], field: 'queries[$i]'),
    ];
  }

  static List<SchematicPart> _validatePartsAndQueries(
    List<SchematicPart> parts,
    List<SchematicQuery> queries,
  ) {
    final byId = <String, SchematicPart>{};
    final elementIds = <String>{};
    for (final part in parts) {
      if (byId.containsKey(part.id)) {
        throw FormatException('Duplicate part "id": "${part.id}".');
      }
      byId[part.id] = part;
      if (part.type != PartType.gnd) {
        elementIds.add(part.id);
      }
    }
    for (final part in parts) {
      final control = part.control;
      if (control == null) {
        continue;
      }
      if (control.isCurrent) {
        final ref = control.current!;
        if (!elementIds.contains(ref)) {
          throw FormatException(
            'Unknown "control" current reference "$ref" '
            'in part "${part.id}".',
          );
        }
      } else {
        for (final pinRef in control.voltage!) {
          _validatePinRef(pinRef, byId, 'control.voltage');
        }
      }
    }
    for (var i = 0; i < queries.length; i++) {
      final query = queries[i];
      switch (query) {
        case SchematicVoltageQuery(:final between):
          for (final pinRef in between) {
            _validatePinRef(pinRef, byId, 'queries[$i].between');
          }
        case SchematicCurrentQuery(:final element):
          _validateElementRef(element, elementIds, 'queries[$i].element');
        case SchematicPowerQuery(:final element):
          _validateElementRef(element, elementIds, 'queries[$i].element');
        case SchematicTheveninQuery(:final port, :final exclude):
          for (final pinRef in port) {
            _validatePinRef(pinRef, byId, 'queries[$i].port');
          }
          for (final id in exclude) {
            _validateElementRef(id, elementIds, 'queries[$i].exclude');
          }
        case SchematicNortonQuery(:final port, :final exclude):
          for (final pinRef in port) {
            _validatePinRef(pinRef, byId, 'queries[$i].port');
          }
          for (final id in exclude) {
            _validateElementRef(id, elementIds, 'queries[$i].exclude');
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
        other.acFrequency != acFrequency ||
        !listEquals(other.parts, parts) ||
        other.wires.length != wires.length ||
        !listEquals(other.queries, queries)) {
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
        acFrequency,
        Object.hashAll(parts),
        Object.hashAll(wires.map(Object.hashAll)),
        Object.hashAll(queries),
      );

  @override
  String toString() => 'Schematic(version: $version, acFrequency: $acFrequency, '
      'parts: $parts, wires: $wires, queries: $queries)';
}

class _V1PartDraft {
  _V1PartDraft({
    required this.id,
    required this.type,
    required this.pins,
    required this.value,
    required this.confidence,
    required this.voltageControlPoints,
    required this.currentControlId,
  });

  final String id;
  final PartType type;
  final List<GridPoint> pins;
  final double? value;
  final double confidence;
  final List<GridPoint>? voltageControlPoints;
  final String? currentControlId;
}

Schematic _migrateSchematicV1(
  List<Object?> rawParts,
  List<List<GridPoint>> wires,
) {
  final drafts = <_V1PartDraft>[];
  final seen = <String>{};
  final elementIds = <String>{};

  for (final rawPart in rawParts) {
    final map = requireMap(rawPart, 'part');
    final id = requireValidId(requireField(map, 'id'), 'id');
    if (!seen.add(id)) {
      throw FormatException('Duplicate part "id": "${id}".');
    }
    final type = PartType.fromJson(requireField(map, 'type'));
    final rawPins = requireList(requireField(map, 'pins'), 'pins');
    final expectedPins = type.pinCount;
    if (rawPins.length != expectedPins) {
      throw FormatException(
        'Field "pins" must have exactly $expectedPins '
        '${expectedPins == 1 ? 'entry' : 'entries'} '
        'for type "${type.jsonName}".',
      );
    }
    final pins = rawPins.map((pin) => _parsePoint(pin, 'pins')).toList();

    final double? value;
    if (!type.hasValue) {
      if (map.containsKey('value') && map['value'] != null) {
        throw FormatException(
          'Field "value" is not allowed for ${type.jsonName} part "$id".',
        );
      }
      value = null;
      if (type != PartType.gnd) {
        elementIds.add(id);
      }
    } else {
      value = requireFiniteDouble(requireField(map, 'value'), 'value');
      if (type == PartType.r && value <= 0.0) {
        throw FormatException('Field "value" must be > 0 for resistor "$id".');
      }
      elementIds.add(id);
    }

    final confidence = map.containsKey('confidence')
        ? requireFiniteDouble(map['confidence'], 'confidence')
        : 1.0;

    List<GridPoint>? voltageControlPoints;
    String? currentControlId;
    final rawControl = map['control'];
    if (rawControl != null) {
      final ctrlMap = requireMap(rawControl, 'control');
      final hasVoltage = ctrlMap.containsKey('voltage');
      final hasCurrent = ctrlMap.containsKey('current');
      if (hasVoltage == hasCurrent) {
        throw FormatException(
          'Field "control" must specify exactly one of "voltage" or "current".',
        );
      }
      if (hasVoltage) {
        final rawPoints = requireList(ctrlMap['voltage'], 'control.voltage');
        if (rawPoints.length != 2) {
          throw FormatException(
            'Field "control.voltage" must have exactly 2 points.',
          );
        }
        voltageControlPoints = [
          _parsePoint(rawPoints[0], 'control.voltage'),
          _parsePoint(rawPoints[1], 'control.voltage'),
        ];
      } else {
        currentControlId =
            requireValidId(ctrlMap['current'], 'control.current');
      }
    }

    drafts.add(
      _V1PartDraft(
        id: id,
        type: type,
        pins: pins,
        value: value,
        confidence: confidence,
        voltageControlPoints: voltageControlPoints,
        currentControlId: currentControlId,
      ),
    );
  }

  SchematicConnectivity? connectivity;
  SchematicConnectivity getConnectivity() =>
      connectivity ??= SchematicConnectivity.fromPinsAndWires(
        partPins: drafts.map((d) => d.pins).toList(),
        wires: wires,
      );

  PinRef? firstPinAt(GridPoint pt) {
    for (final draft in drafts) {
      final names = partPinNames[draft.type]!;
      for (var i = 0; i < draft.pins.length; i++) {
        if (draft.pins[i] == pt) {
          return PinRef(part: draft.id, pin: names[i]);
        }
      }
    }
    return null;
  }

  PinRef resolveV1Point(GridPoint pt, String partId) {
    final exact = firstPinAt(pt);
    if (exact != null) {
      return exact;
    }
    final conn = getConnectivity();
    final root = conn.findRootForControlPoint(
      pt,
      partId: partId,
      field: 'control.voltage',
    );
    if (root == null) {
      throw FormatException(
        'Control point $pt is not on a named node '
        '(field "control.voltage") in part "$partId".',
      );
    }
    for (final draft in drafts) {
      final names = partPinNames[draft.type]!;
      for (var i = 0; i < draft.pins.length; i++) {
        if (conn.rootOfPoint(draft.pins[i]) == root) {
          return PinRef(part: draft.id, pin: names[i]);
        }
      }
    }
    throw FormatException(
      'Control point $pt is not on a named node '
      '(field "control.voltage") in part "$partId".',
    );
  }

  final parts = <SchematicPart>[];
  for (final draft in drafts) {
    SchematicControl? control;
    if (draft.voltageControlPoints != null) {
      control = SchematicControl.voltage([
        resolveV1Point(draft.voltageControlPoints![0], draft.id),
        resolveV1Point(draft.voltageControlPoints![1], draft.id),
      ]);
    } else if (draft.currentControlId != null) {
      if (!elementIds.contains(draft.currentControlId!)) {
        throw FormatException(
          'Unknown "control" current reference "${draft.currentControlId}" '
          'in part "${draft.id}".',
        );
      }
      control = SchematicControl.current(draft.currentControlId!);
    }
    parts.add(
      SchematicPart(
        id: draft.id,
        type: draft.type,
        pins: draft.pins,
        value: draft.value,
        control: control,
        confidence: draft.confidence,
      ),
    );
  }

  return Schematic(
    version: supportedVersion,
    parts: parts,
    wires: wires,
    queries: const [],
  );
}
