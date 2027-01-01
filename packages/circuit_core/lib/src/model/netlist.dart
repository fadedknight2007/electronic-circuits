import 'json_helpers.dart';
import 'query.dart';

enum ControlKind { none, voltage, current }

enum ElementType {
  r('R', ControlKind.none),
  v('V', ControlKind.none),
  i('I', ControlKind.none),
  vcvs('VCVS', ControlKind.voltage),
  vccs('VCCS', ControlKind.voltage),
  ccvs('CCVS', ControlKind.current),
  cccs('CCCS', ControlKind.current),
  opamp('OPAMP', ControlKind.none);

  const ElementType(this.jsonName, this.controlKind);

  final String jsonName;
  final ControlKind controlKind;

  int get nodeCount => this == ElementType.opamp ? 3 : 2;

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
  if (type == ElementType.opamp && finite != 0.0) {
    throw FormatException('Field "value" must be 0 for OPAMP element "$id".');
  }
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
        current = validateId(elementId, 'control.current');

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
      requireValidId(map['current'], 'control.current'),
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
    required ElementType type,
    required List<String> nodes,
    required double value,
    Control? control,
  }) : this._(
          id: validateId(id, 'id'),
          type: type,
          nodes: nodes,
          value: validateElementValue(
            type,
            value,
            validateId(id, 'id'),
          ),
          control: validateElementControl(
            type,
            control,
            validateId(id, 'id'),
          ),
        );

  Element._({
    required this.id,
    required this.type,
    required List<String> nodes,
    required this.value,
    required this.control,
  }) : nodes = List<String>.unmodifiable(_validateNodes(type, nodes));

  factory Element.fromJson(Object? json) {
    final map = requireMap(json, 'element');
    final id = requireValidId(requireField(map, 'id'), 'id');
    final type = ElementType.fromJson(requireField(map, 'type'));
    final rawNodes = requireList(requireField(map, 'nodes'), 'nodes');
    final expectedNodes = type.nodeCount;
    if (rawNodes.length != expectedNodes) {
      throw FormatException(
        'Field "nodes" must have exactly $expectedNodes entries '
        'for type "${type.jsonName}".',
      );
    }
    final nodes = [
      for (final rawNode in rawNodes) requireNonEmptyString(rawNode, 'nodes'),
    ];
    final double value;
    if (type == ElementType.opamp) {
      if (map.containsKey('value') && map['value'] != null) {
        throw FormatException(
          'Field "value" is not allowed for OPAMP element "$id".',
        );
      }
      value = 0.0;
    } else {
      value = requireFiniteDouble(requireField(map, 'value'), 'value');
    }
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
      if (type != ElementType.opamp) 'value': value,
    };
    if (control != null) {
      json['control'] = control!.toJson();
    }
    return json;
  }

  static List<String> _validateNodes(ElementType type, List<String> nodes) {
    final expectedNodes = type.nodeCount;
    if (nodes.length != expectedNodes) {
      throw FormatException(
        'Field "nodes" must have exactly $expectedNodes entries '
        'for type "${type.jsonName}".',
      );
    }
    return [
      for (final node in nodes) requireNonEmptyString(node, 'nodes'),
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

/// Package-internal constructor for solver-synthesized elements such as
/// `__isc` and `__test`. Hidden from the public `circuit_core` export.
Element internalElement({
  required String id,
  required ElementType type,
  required List<String> nodes,
  required double value,
  Control? control,
}) {
  final validId = requireNonEmptyString(id, 'id');
  return Element._(
    id: validId,
    type: type,
    nodes: nodes,
    value: validateElementValue(type, value, validId),
    control: validateElementControl(type, control, validId),
  );
}

void _validateNetlistNodeRef(
  String node,
  Set<String> knownNodes,
  String field,
) {
  if (!knownNodes.contains(node)) {
    throw FormatException('Unknown node "$node" in "$field".');
  }
}

void _validateNetlistElementRef(
  String id,
  Set<String> elementIds,
  String field,
) {
  if (!elementIds.contains(id)) {
    throw FormatException('Unknown element "$id" in "$field".');
  }
}

class Netlist {
  Netlist({
    int version = supportedVersion,
    required String ground,
    required List<Element> elements,
    List<NetlistQuery> queries = const [],
  })  : version = validateVersion(version),
        ground = requireNonEmptyString(ground, 'ground'),
        elements = List<Element>.unmodifiable(
          _validateElementsAndQueries(elements, ground, queries),
        ),
        queries = List<NetlistQuery>.unmodifiable(queries);

  factory Netlist.fromJson(Object? json) {
    final map = requireMap(json, 'netlist');
    final version = requireInputVersion(requireField(map, 'version'));
    final ground = requireNonEmptyString(requireField(map, 'ground'), 'ground');
    final rawElements = requireList(requireField(map, 'elements'), 'elements');
    final elements = rawElements.map(Element.fromJson).toList();
    final queries = version == 1 ? const <NetlistQuery>[] : _parseQueries(map);
    return Netlist(
      version: supportedVersion,
      ground: ground,
      elements: elements,
      queries: queries,
    );
  }

  final int version;
  final String ground;
  final List<Element> elements;
  final List<NetlistQuery> queries;

  Map<String, Object?> toJson() => {
        'version': version,
        'ground': ground,
        'elements': elements.map((element) => element.toJson()).toList(),
        'queries': queries.map((query) => query.toJson()).toList(),
      };

  static List<NetlistQuery> _parseQueries(Map<String, Object?> map) {
    if (!map.containsKey('queries')) {
      return const [];
    }
    final rawQueries = requireList(map['queries'], 'queries');
    return [
      for (var i = 0; i < rawQueries.length; i++)
        NetlistQuery.fromJson(rawQueries[i], field: 'queries[$i]'),
    ];
  }

  static List<Element> _validateElementsAndQueries(
    List<Element> elements,
    String ground,
    List<NetlistQuery> queries,
  ) {
    validateUniqueIdsAndControls(
      elements.map((e) => e.id).toList(),
      elements.map((e) => e.control).toList(),
      'element',
    );
    final elementIds = {for (final e in elements) e.id};
    final knownNodes = <String>{ground};
    for (final element in elements) {
      knownNodes.addAll(element.nodes);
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
    for (var i = 0; i < queries.length; i++) {
      final query = queries[i];
      switch (query) {
        case NetlistVoltageQuery(:final between):
          for (final node in between) {
            _validateNetlistNodeRef(node, knownNodes, 'queries[$i].between');
          }
        case NetlistCurrentQuery(:final element):
          _validateNetlistElementRef(element, elementIds, 'queries[$i].element');
        case NetlistPowerQuery(:final element):
          _validateNetlistElementRef(element, elementIds, 'queries[$i].element');
        case NetlistTheveninQuery(:final port, :final exclude):
          for (final node in port) {
            _validateNetlistNodeRef(node, knownNodes, 'queries[$i].port');
          }
          for (final id in exclude) {
            _validateNetlistElementRef(id, elementIds, 'queries[$i].exclude');
          }
        case NetlistNortonQuery(:final port, :final exclude):
          for (final node in port) {
            _validateNetlistNodeRef(node, knownNodes, 'queries[$i].port');
          }
          for (final id in exclude) {
            _validateNetlistElementRef(id, elementIds, 'queries[$i].exclude');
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
        listEquals(other.elements, elements) &&
        listEquals(other.queries, queries);
  }

  @override
  int get hashCode => Object.hash(
        version,
        ground,
        Object.hashAll(elements),
        Object.hashAll(queries),
      );

  @override
  String toString() => 'Netlist(version: $version, ground: $ground, '
      'elements: $elements, queries: $queries)';
}
