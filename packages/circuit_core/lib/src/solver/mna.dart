import '../model/netlist.dart';
import '../model/solution.dart';
import 'gaussian.dart';
import 'validation.dart';

/// Heuristic warning produced by [circuitWarnings]. Warnings do not prevent
/// [solve] from returning a solution.
sealed class CircuitWarning {
  const CircuitWarning(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// Heuristic warning indicating that an ideal op-amp may be wired with
/// positive feedback (not an error; the circuit still solves normally).
final class PositiveFeedback extends CircuitWarning {
  const PositiveFeedback(this.opampId)
      : super('Op-amp "$opampId" may have positive feedback.');

  final String opampId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PositiveFeedback && other.opampId == opampId);

  @override
  int get hashCode => opampId.hashCode;

  @override
  String toString() => 'PositiveFeedback($opampId)';
}

class _MnaSystem {
  _MnaSystem({
    required this.orderedNodes,
    required this.nodeIndex,
    required this.matrix,
    required this.rhs,
    required this.unknownIds,
    required this.rowIds,
  });

  final List<String> orderedNodes;
  final Map<String, int> nodeIndex;
  final List<List<double>> matrix;
  final List<double> rhs;
  final List<String> unknownIds;
  final List<String> rowIds;
}

_MnaSystem _assembleMna(
  Netlist netlist, {
  bool zeroIndependentSources = false,
  int? testOpampIndex,
  double s = 0.0,
}) {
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
    final iCol = numNodes + eIdx;
    final row = numNodes + eIdx;

    if (element.type == ElementType.opamp) {
      final inp = element.nodes[0];
      final inn = element.nodes[1];
      final out = element.nodes[2];

      // KCL: I_out leaves the out pin into the circuit, so -I_out in out row.
      // Nothing is stamped in inp or inn rows.
      if (out != ground) {
        matrix[nodeIndex[out]!][iCol] -= 1.0;
      }

      if (eIdx == testOpampIndex) {
        // Test constraint for positive-feedback heuristic: v(out_k) = 1.
        addVoltageCoeff(row, out, 1.0, element.id);
        rhs[row] = 1.0;
      } else {
        // Ideal op-amp constraint: v(inp) - v(inn) = 0.
        addVoltageCoeff(row, inp, 1.0, element.id);
        addVoltageCoeff(row, inn, -1.0, element.id);
      }
      continue;
    }

    final a = element.nodes[0];
    final b = element.nodes[1];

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
        rhs[row] = zeroIndependentSources ? 0.0 : element.value;
      case ElementType.i:
        // i = value
        matrix[row][iCol] += 1.0;
        rhs[row] = zeroIndependentSources ? 0.0 : element.value;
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
      case ElementType.c:
        // i - s*C*(va - vb) = 0  =>  -s*C*va + s*C*vb + i = 0
        addVoltageCoeff(row, a, -s * element.value, element.id);
        addVoltageCoeff(row, b, s * element.value, element.id);
        matrix[row][iCol] += 1.0;
      case ElementType.l:
        // (va - vb) - s*L*i = 0
        addVoltageCoeff(row, a, 1.0, element.id);
        addVoltageCoeff(row, b, -1.0, element.id);
        matrix[row][iCol] -= s * element.value;
      case ElementType.opamp:
        throw StateError('Handled above.');
    }
  }

  return _MnaSystem(
    orderedNodes: orderedNodes,
    nodeIndex: nodeIndex,
    matrix: matrix,
    rhs: rhs,
    unknownIds: unknownIds,
    rowIds: rowIds,
  );
}

/// Solves a DC [netlist] using Modified Nodal Analysis with every non-ground
/// node voltage and every element current as unknowns.
Solution solve(Netlist netlist) {
  final acSourceIds = [
    for (final element in netlist.elements)
      if (element.ac != null) element.id,
  ];
  if (acSourceIds.isNotEmpty) {
    throw AcCircuit(acSourceIds);
  }
  validateNetlist(netlist);

  final ground = netlist.ground;
  final elements = netlist.elements;
  final system = _assembleMna(netlist);
  final numNodes = system.orderedNodes.length;
  final numElements = elements.length;

  final List<double> x;
  try {
    x = solveLinearSystem(system.matrix, system.rhs);
  } on SingularMatrixException catch (e) {
    final involved = <String>{
      system.unknownIds[e.pivotColumn],
      for (final rowIdx in e.remainingRows) system.rowIds[rowIdx],
    }.toList();
    throw SingularCircuit(involved);
  }

  final nodeVoltages = <String, double>{ground: 0.0};
  for (var i = 0; i < numNodes; i++) {
    nodeVoltages[system.orderedNodes[i]] = x[i];
  }

  final elementCurrents = <String, double>{};
  final elementPowers = <String, double>{};
  for (var eIdx = 0; eIdx < numElements; eIdx++) {
    final element = elements[eIdx];
    final current = x[numNodes + eIdx];
    final double power;
    if (element.type == ElementType.opamp) {
      final vOut = nodeVoltages[element.nodes[2]]!;
      power = -vOut * current;
    } else {
      final va = nodeVoltages[element.nodes[0]]!;
      final vb = nodeVoltages[element.nodes[1]]!;
      power = (va - vb) * current;
    }
    elementCurrents[element.id] = current;
    elementPowers[element.id] = power == 0.0 ? 0.0 : power;
  }

  return Solution(
    nodeVoltages: nodeVoltages,
    elementCurrents: elementCurrents,
    elementPowers: elementPowers,
  );
}

/// Computes heuristic [CircuitWarning]s for [netlist].
///
/// This is a heuristic check, not a stability analysis or error: for each
/// op-amp `k`, all independent voltage and current sources are set to `0`,
/// `k`'s constraint row is replaced with `v(out_k) = 1` (while dependent
/// sources and other op-amps remain active), and `PositiveFeedback(k.id)` is
/// emitted when `v(inp_k) - v(inn_k) > 1e-9`.
///
/// Reactive elements `C` and `L` are evaluated at real `s = omega` when the
/// netlist has at least one `ac` source and an `acFrequency`; otherwise
/// `s = 0`. Singular test systems and op-amps whose `out` pin is tied to
/// ground emit nothing.
List<CircuitWarning> circuitWarnings(Netlist netlist) {
  final ground = netlist.ground;
  final elements = netlist.elements;
  final hasAcSource = elements.any((e) => e.ac != null);
  final freq = netlist.acFrequency;
  final s = (hasAcSource && freq != null) ? freq.omega : 0.0;
  final warnings = <CircuitWarning>[];

  for (var k = 0; k < elements.length; k++) {
    final element = elements[k];
    if (element.type != ElementType.opamp) {
      continue;
    }
    final inp = element.nodes[0];
    final inn = element.nodes[1];
    final out = element.nodes[2];
    if (out == ground) {
      // v(out) = 1 becomes 0 = 1 (singular); emit nothing.
      continue;
    }

    final system = _assembleMna(
      netlist,
      zeroIndependentSources: true,
      testOpampIndex: k,
      s: s,
    );

    final List<double> x;
    try {
      x = solveLinearSystem(system.matrix, system.rhs);
    } on SingularMatrixException {
      continue;
    }

    final vInp = inp == ground ? 0.0 : x[system.nodeIndex[inp]!];
    final vInn = inn == ground ? 0.0 : x[system.nodeIndex[inn]!];
    if (vInp - vInn > 1e-9) {
      warnings.add(PositiveFeedback(element.id));
    }
  }

  return warnings;
}
