import '../model/netlist.dart';
import '../model/schematic.dart';
import 'connectivity.dart';

class ConversionResult {
  ConversionResult({
    required this.netlist,
    required Map<GridPoint, String> nodeOfPoint,
  }) : nodeOfPoint = Map<GridPoint, String>.unmodifiable(nodeOfPoint);

  final Netlist netlist;
  final Map<GridPoint, String> nodeOfPoint;
}

/// Converts a [schematic] into a [Netlist] using Union-Find connectivity over
/// part pins and orthogonal wire segments.
ConversionResult toNetlist(Schematic schematic) {
  const groundName = '0';

  final connectivity = SchematicConnectivity.fromPinsAndWires(
    partPins: schematic.parts.map((p) => p.pins).toList(),
    wires: schematic.wires,
  );

  // Assign node names: any net containing a GND pin is "0".
  final nameOfRoot = <int, String>{};
  for (final part in schematic.parts) {
    if (part.type == PartType.gnd) {
      nameOfRoot[connectivity.rootOfPoint(part.pins[0])] = groundName;
    }
  }

  // Remaining nets with at least one element pin get "1", "2", ... in order
  // of first appearance (parts in list order, pins in order).
  var nextNode = 1;
  for (final part in schematic.parts) {
    if (part.type == PartType.gnd) {
      continue;
    }
    for (final pin in part.pins) {
      final root = connectivity.rootOfPoint(pin);
      nameOfRoot.putIfAbsent(root, () => '${nextNode++}');
    }
  }

  // Map every pin and wire vertex on a named node to its node name.
  final nodeOfPoint = <GridPoint, String>{};
  for (final pt in connectivity.points) {
    final name = nameOfRoot[connectivity.rootOfPoint(pt)];
    if (name != null) {
      nodeOfPoint[pt] = name;
    }
  }

  final byId = <String, SchematicPart>{
    for (final part in schematic.parts) part.id: part,
  };

  String resolvePinRef(PinRef ref) {
    final target = byId[ref.part]!;
    final pinIndex = target.type.indexOfPin(ref.pin);
    return nodeOfPoint[target.pins[pinIndex]]!;
  }

  // Build Netlist elements (excluding GND parts).
  final elements = <Element>[];
  for (final part in schematic.parts) {
    if (part.type == PartType.gnd) {
      continue;
    }
    final value = part.value;
    if (value == null) {
      throw FormatException(
        'Missing required field "value" for part "${part.id}".',
      );
    }
    final nodes = part.pins.map((pin) => nodeOfPoint[pin]!).toList();
    Control? control;
    final rawControl = part.control;
    if (rawControl != null) {
      if (rawControl.isVoltage) {
        final ctrlRefs = rawControl.voltage!;
        control = Control.voltage([
          resolvePinRef(ctrlRefs[0]),
          resolvePinRef(ctrlRefs[1]),
        ]);
      } else {
        control = Control.current(rawControl.current!);
      }
    }
    elements.add(
      Element(
        id: part.id,
        type: part.type.toElementType(),
        nodes: nodes,
        value: value,
        control: control,
      ),
    );
  }

  return ConversionResult(
    netlist: Netlist(
      version: schematic.version,
      ground: groundName,
      elements: elements,
    ),
    nodeOfPoint: nodeOfPoint,
  );
}
