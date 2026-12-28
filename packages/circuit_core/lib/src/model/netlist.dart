import 'json_helpers.dart';

enum ControlKind { none, voltage, current }

enum ElementType {
  r('R', ControlKind.none),
  v('V', ControlKind.none),
  i('I', ControlKind.none),
  vcvs('VCVS', ControlKind.voltage),
  vccs('VCCS', ControlKind.voltage),
  ccvs('CCVS', ControlKind.current),
  cccs('CCCS', ControlKind.current);

  const ElementType(this.jsonName, this.controlKind);

  final String jsonName;
  final ControlKind controlKind;

  static ElementType fromJson(Object? value) {
    if (value is String) {
      for (final type in ElementType.values) {
        if (type.jsonName == value) {
          return type;
        }
      }
    }
    throw FormatException('Unknown element "type": $value.');
  }

  String toJson() => jsonName;
}

double validateElementValue(ElementType type, double value, String id) {
  final finite = validateFiniteDouble(value, 'value');
  if (type == ElementType.r && finite <= 0.0) {
    throw FormatException('Field "value" must be > 0 for resistor "$id".');
  }
  return finite;
}

Control? validateElementControl(ElementType type, Control? control, String id) {
  switch (type.controlKind) {
    case ControlKind.none:
      if (control != null) {
        throw FormatException(
          'Field "control" is not allowed for element "$id" '
          'of type "${type.jsonName}".',
        );
      }
      return null;
    case ControlKind.voltage:
      if (control == null || !control.isVoltage) {
        throw FormatException(
          'Field "control" must specify "voltage" for element "$id" '
          'of type "${type.jsonName}".',
        );
      }
      return control;
    case ControlKind.current:
      if (control == null || !control.isCurrent) {
        throw FormatException(
          'Field "control" must specify "current" for element "$id" '
          'of type "${type.jsonName}".',
        );
      }
      return control;
  }
}

void validateUniqueIdsAndControls(
  List<String> ids,
  List<Control?> controls,
  String itemLabel,
) {
  final seen = <String>{};
  for (final id in ids) {
    if (!seen.add(id)) {
      throw FormatException('Duplicate $itemLabel "id": "$id".');
    }
  }
  for (var i = 0; i < ids.length; i++) {
    final control = controls[i];
    if (control != null && control.isCurrent) {
      final ref = control.current!;
      if (!seen.contains(ref)) {
        throw FormatException(
          'Unknown "control" current reference "$ref" '
          'in $itemLabel "${ids[i]}".',
        );
      }
    }
  }
}

class Control {
  Control.voltage(List<String> nodes)
      : voltage = List<String>.unmodifiable(_validateVoltageNodes(nodes)),
        current = null;

  Control.current(String elementId)
      : voltage = null,
        current = requireNonEmptyString(elementId, 'control.current');

  factory Control.fromJson(Object? json) {
    final map = requireMap(json, 'control');
    final hasVoltage = map.containsKey('voltage');
    final hasCurrent = map.containsKey('current');
    if (hasVoltage == hasCurrent) {
      throw FormatException(
        'Field "control" must specify exactly one of "voltage" or "current".',
      );
    }
    if (hasVoltage) {
      final rawNodes = requireList(map['voltage'], 'control.voltage');
      if (rawNodes.length != 2) {
        throw FormatException(
          'Field "control.voltage" must have exactly 2 entries.',
        );
      }
      return Control.voltage([
        requireNonEmptyString(rawNodes[0], 'control.voltage'),
        requireNonEmptyString(rawNodes[1], 'control.voltage'),
      ]);
    }
    return Control.current(
      requireNonEmptyString(map['current'], 'control.current'),
    );
  }

  final List<String>? voltage;
  final String? current;

  bool get isVoltage => voltage != null;
  bool get isCurrent => current != null;

  Map<String, Object?> toJson() {
    if (voltage != null) {
      return {'voltage': List<String>.from(voltage!)};
    }
    return {'current': current!};
  }

  static List<String> _validateVoltageNodes(List<String> nodes) {
    if (nodes.length != 2) {
      throw FormatException(
        'Field "control.voltage" must have exactly 2 entries.',
      );
    }
    return [
      requireNonEmptyString(nodes[0], 'control.voltage'),
      requireNonEmptyString(nodes[1], 'control.voltage'),
    ];
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! Control) {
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
      ? 'Control.voltage($voltage)'
      : 'Control.current($current)';
}

class Element {
  Element({
    required String id,
    required this.type,
    required List<String> nodes,
    required double value,
    Control? control,
  })  : id = requireNonEmptyString(id, 'id'),
        nodes = List<String>.unmodifiable(_validateNodes(nodes)),
        value = validateElementValue(
          type,
          value,
          requireNonEmptyString(id, 'id'),
        ),
        control = validateElementControl(
          type,
          control,
          requireNonEmptyString(id, 'id'),
        );

  factory Element.fromJson(Object? json) {
    final map = requireMap(json, 'element');
    final id = requireNonEmptyString(requireField(map, 'id'), 'id');
    final type = ElementType.fromJson(requireField(map, 'type'));
    final rawNodes = requireList(requireField(map, 'nodes'), 'nodes');
    if (rawNodes.length != 2) {
      throw FormatException('Field "nodes" must have exactly 2 entries.');
    }
    final nodes = [
      requireNonEmptyString(rawNodes[0], 'nodes'),
      requireNonEmptyString(rawNodes[1], 'nodes'),
    ];
    final value = requireFiniteDouble(requireField(map, 'value'), 'value');
    final rawControl = map['control'];
    final control = rawControl == null ? null : Control.fromJson(rawControl);
    return Element(
      id: id,
      type: type,
      nodes: nodes,
      value: value,
      control: control,
    );
  }

  final String id;
  final ElementType type;
  final List<String> nodes;
  final double value;
  final Control? control;

  Map<String, Object?> toJson() {
    final json = <String, Object?>{
      'id': id,
      'type': type.toJson(),
      'nodes': List<String>.from(nodes),
      'value': value,
    };
    if (control != null) {
      json['control'] = control!.toJson();
    }
    return json;
  }

  static List<String> _validateNodes(List<String> nodes) {
    if (nodes.length != 2) {
      throw FormatException('Field "nodes" must have exactly 2 entries.');
    }
    return [
      requireNonEmptyString(nodes[0], 'nodes'),
      requireNonEmptyString(nodes[1], 'nodes'),
    ];
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is Element &&
        other.id == id &&
        other.type == type &&
        listEquals(other.nodes, nodes) &&
        other.value == value &&
        other.control == control;
  }

  @override
  int get hashCode =>
      Object.hash(id, type, Object.hashAll(nodes), value, control);

  @override
  String toString() =>
      'Element(id: $id, type: ${type.jsonName}, nodes: $nodes, '
      'value: $value, control: $control)';
}

class Netlist {
  Netlist({
    required int version,
    required String ground,
    required List<Element> elements,
  })  : version = validateVersion(version),
        ground = requireNonEmptyString(ground, 'ground'),
        elements = List<Element>.unmodifiable(
          _validateElements(elements, ground),
        );

  factory Netlist.fromJson(Object? json) {
    final map = requireMap(json, 'netlist');
    final version = requireVersion(requireField(map, 'version'));
    final ground = requireNonEmptyString(requireField(map, 'ground'), 'ground');
    final rawElements = requireList(requireField(map, 'elements'), 'elements');
    final elements = rawElements.map(Element.fromJson).toList();
    return Netlist(version: version, ground: ground, elements: elements);
  }

  final int version;
  final String ground;
  final List<Element> elements;

  Map<String, Object?> toJson() => {
        'version': version,
        'ground': ground,
        'elements': elements.map((element) => element.toJson()).toList(),
      };

  static List<Element> _validateElements(
    List<Element> elements,
    String ground,
  ) {
    validateUniqueIdsAndControls(
      elements.map((e) => e.id).toList(),
      elements.map((e) => e.control).toList(),
      'element',
    );
    final knownNodes = <String>{ground};
    for (final element in elements) {
      knownNodes
        ..add(element.nodes[0])
        ..add(element.nodes[1]);
    }
    for (final element in elements) {
      final control = element.control;
      if (control != null && control.isVoltage) {
        for (final node in control.voltage!) {
          if (!knownNodes.contains(node)) {
            throw FormatException(
              'Unknown "control.voltage" node "$node" '
              'in element "${element.id}".',
            );
          }
        }
      }
    }
    return elements;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is Netlist &&
        other.version == version &&
        other.ground == ground &&
        listEquals(other.elements, elements);
  }

  @override
  int get hashCode => Object.hash(version, ground, Object.hashAll(elements));

  @override
  String toString() =>
      'Netlist(version: $version, ground: $ground, elements: $elements)';
}
