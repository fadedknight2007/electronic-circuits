import '../model/netlist.dart';
import '../model/solution.dart';
import 'gaussian.dart';
import 'validation.dart';

/// Solves a DC [netlist] using Modified Nodal Analysis with every non-ground
/// node voltage and every element current as unknowns.
Solution solve(Netlist netlist) {
  validateNetlist(netlist);

  final ground = netlist.ground;
  final elements = netlist.elements;

  final nonGroundNodes = <String>{};
  for (final element in elements) {
    for (final node in element.nodes) {
      if (node != ground) {
        nonGroundNodes.add(node);
      }
    }
  }
  final orderedNodes = nonGroundNodes.toList()..sort();
  final nodeIndex = <String, int>{
    for (var i = 0; i < orderedNodes.length; i++) orderedNodes[i]: i,
  };

  final elementIndex = <String, int>{
    for (var i = 0; i < elements.length; i++) elements[i].id: i,
  };

  final numNodes = orderedNodes.length;
  final numElements = elements.length;
  final size = numNodes + numElements;

  final matrix = List<List<double>>.generate(
    size,
    (_) => List<double>.filled(size, 0.0),
  );
  final rhs = List<double>.filled(size, 0.0);
  final unknownIds = <String>[...orderedNodes, ...elements.map((e) => e.id)];
  final rowIds = <String>[...orderedNodes, ...elements.map((e) => e.id)];

  void addVoltageCoeff(int row, String node, double coeff, String elementId) {
    if (node == ground) {
      return;
    }
    final col = nodeIndex[node];
    if (col == null) {
      throw FormatException(
        'Unknown "control.voltage" node "$node" in element "$elementId".',
      );
    }
    matrix[row][col] += coeff;
  }

  for (var eIdx = 0; eIdx < numElements; eIdx++) {
    final element = elements[eIdx];
    final a = element.nodes[0];
    final b = element.nodes[1];
    final iCol = numNodes + eIdx;
    final row = numNodes + eIdx;

    // KCL at non-ground nodes: sum of currents leaving each node = 0.
    // Positive current flows from a to b through the element.
    if (a != ground) {
      matrix[nodeIndex[a]!][iCol] += 1.0;
    }
    if (b != ground) {
      matrix[nodeIndex[b]!][iCol] -= 1.0;
    }

    // Element constitutive equation.
    switch (element.type) {
      case ElementType.r:
        // va - vb = R * i  =>  va - vb - R*i = 0
        addVoltageCoeff(row, a, 1.0, element.id);
        addVoltageCoeff(row, b, -1.0, element.id);
        matrix[row][iCol] -= element.value;
      case ElementType.v:
        // va - vb = value
        addVoltageCoeff(row, a, 1.0, element.id);
        addVoltageCoeff(row, b, -1.0, element.id);
        rhs[row] = element.value;
      case ElementType.i:
        // i = value
        matrix[row][iCol] += 1.0;
        rhs[row] = element.value;
      case ElementType.vcvs:
        // va - vb = gain * (vp - vn)  =>  va - vb - gain*vp + gain*vn = 0
        final ctrlNodes = element.control!.voltage!;
        addVoltageCoeff(row, a, 1.0, element.id);
        addVoltageCoeff(row, b, -1.0, element.id);
        addVoltageCoeff(row, ctrlNodes[0], -element.value, element.id);
        addVoltageCoeff(row, ctrlNodes[1], element.value, element.id);
      case ElementType.vccs:
        // i = gain * (vp - vn)  =>  -gain*vp + gain*vn + i = 0
        final ctrlNodes = element.control!.voltage!;
        addVoltageCoeff(row, ctrlNodes[0], -element.value, element.id);
        addVoltageCoeff(row, ctrlNodes[1], element.value, element.id);
        matrix[row][iCol] += 1.0;
      case ElementType.ccvs:
        // va - vb = gain * ic  =>  va - vb - gain*ic = 0
        final ctrlCol = numNodes + elementIndex[element.control!.current!]!;
        addVoltageCoeff(row, a, 1.0, element.id);
        addVoltageCoeff(row, b, -1.0, element.id);
        matrix[row][ctrlCol] -= element.value;
      case ElementType.cccs:
        // i = gain * ic  =>  i - gain*ic = 0
        final ctrlCol = numNodes + elementIndex[element.control!.current!]!;
        matrix[row][iCol] += 1.0;
        matrix[row][ctrlCol] -= element.value;
    }
  }

  final List<double> x;
  try {
    x = solveLinearSystem(matrix, rhs);
  } on SingularMatrixException catch (e) {
    final involved = <String>{
      unknownIds[e.pivotColumn],
      for (final rowIdx in e.remainingRows) rowIds[rowIdx],
    }.toList();
    throw SingularCircuit(involved);
  }

  final nodeVoltages = <String, double>{ground: 0.0};
  for (var i = 0; i < numNodes; i++) {
    nodeVoltages[orderedNodes[i]] = x[i];
  }

  final elementCurrents = <String, double>{};
  final elementPowers = <String, double>{};
  for (var eIdx = 0; eIdx < numElements; eIdx++) {
    final element = elements[eIdx];
    final current = x[numNodes + eIdx];
    final va = nodeVoltages[element.nodes[0]]!;
    final vb = nodeVoltages[element.nodes[1]]!;
    final power = (va - vb) * current;
    elementCurrents[element.id] = current;
    elementPowers[element.id] = power == 0.0 ? 0.0 : power;
  }

  return Solution(
    nodeVoltages: nodeVoltages,
    elementCurrents: elementCurrents,
    elementPowers: elementPowers,
  );
}
