import 'dart:math' as math;

import '../model/netlist.dart';
import 'complex.dart';
import 'complex_gaussian.dart';
import 'gaussian.dart';
import 'validation.dart';

/// Phasor solution returned by [solveAc].
///
/// Peak-value phasors (cosine reference): complex power is absorbed power
/// `S = ½ V I*` (and `S = -½ V_out I_out*` for ideal op-amps).
class AcSolution {
  AcSolution({
    required this.omega,
    required Map<String, Complex> nodeVoltages,
    required Map<String, Complex> elementCurrents,
    required Map<String, Complex> elementPowers,
  })  : nodeVoltages = Map<String, Complex>.unmodifiable(nodeVoltages),
        elementCurrents = Map<String, Complex>.unmodifiable(elementCurrents),
        elementPowers = Map<String, Complex>.unmodifiable(elementPowers);

  final double omega;
  final Map<String, Complex> nodeVoltages;
  final Map<String, Complex> elementCurrents;
  final Map<String, Complex> elementPowers;

  @override
  String toString() => 'AcSolution(omega: $omega, nodeVoltages: $nodeVoltages, '
      'elementCurrents: $elementCurrents, elementPowers: $elementPowers)';
}

Complex _cleanComplexZero(Complex z) => Complex(
      z.re == 0.0 ? 0.0 : z.re,
      z.im == 0.0 ? 0.0 : z.im,
    );

/// Solves a single-frequency AC steady-state [netlist] using complex Modified
/// Nodal Analysis (peak phasors, cosine reference).
///
/// Pre-checks in order:
/// 1. At least one `ac` source must exist ([NoAcSource]).
/// 2. [Netlist.acFrequency] must be present ([MissingFrequency]).
/// 3. No independent `V` or `I` source may have a non-zero DC value alongside
///    AC sources ([MixedSources]); zero-value DC sources are allowed.
/// 4. [validateNetlistAc] structural checks (with `C` and `L` as passive edges).
AcSolution solveAc(Netlist netlist) {
  final elements = netlist.elements;
  final ground = netlist.ground;

  final hasAcSource = elements.any((e) => e.ac != null);
  if (!hasAcSource) {
    throw NoAcSource();
  }

  final freq = netlist.acFrequency;
  if (freq == null) {
    throw MissingFrequency();
  }

  final mixedDcIds = [
    for (final element in elements)
      if ((element.type == ElementType.v || element.type == ElementType.i) &&
          element.ac == null &&
          element.value != 0.0)
        element.id,
  ];
  if (mixedDcIds.isNotEmpty) {
    throw MixedSources(mixedDcIds);
  }

  validateNetlistAc(netlist);

  final omega = freq.omega;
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

  final matrix = List<List<Complex>>.generate(
    size,
    (_) => List<Complex>.filled(size, Complex.zero),
  );
  final rhs = List<Complex>.filled(size, Complex.zero);
  final unknownIds = <String>[...orderedNodes, ...elements.map((e) => e.id)];
  final rowIds = <String>[...orderedNodes, ...elements.map((e) => e.id)];

  void addVoltageCoeff(int row, String node, Complex coeff, String elementId) {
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

      if (out != ground) {
        matrix[nodeIndex[out]!][iCol] -= Complex.one;
      }
      addVoltageCoeff(row, inp, Complex.one, element.id);
      addVoltageCoeff(row, inn, -Complex.one, element.id);
      continue;
    }

    final a = element.nodes[0];
    final b = element.nodes[1];

    if (a != ground) {
      matrix[nodeIndex[a]!][iCol] += Complex.one;
    }
    if (b != ground) {
      matrix[nodeIndex[b]!][iCol] -= Complex.one;
    }

    switch (element.type) {
      case ElementType.r:
        addVoltageCoeff(row, a, Complex.one, element.id);
        addVoltageCoeff(row, b, -Complex.one, element.id);
        matrix[row][iCol] -= Complex(element.value);
      case ElementType.c:
        // i - j*omega*C*(va - vb) = 0
        final jwc = Complex(0.0, omega * element.value);
        addVoltageCoeff(row, a, -jwc, element.id);
        addVoltageCoeff(row, b, jwc, element.id);
        matrix[row][iCol] += Complex.one;
      case ElementType.l:
        // (va - vb) - j*omega*L*i = 0
        final jwl = Complex(0.0, omega * element.value);
        addVoltageCoeff(row, a, Complex.one, element.id);
        addVoltageCoeff(row, b, -Complex.one, element.id);
        matrix[row][iCol] -= jwl;
      case ElementType.v:
        addVoltageCoeff(row, a, Complex.one, element.id);
        addVoltageCoeff(row, b, -Complex.one, element.id);
        final ac = element.ac;
        rhs[row] = ac == null
            ? Complex.zero
            : Complex.fromPolar(ac.amplitude, ac.phaseDeg * math.pi / 180.0);
      case ElementType.i:
        matrix[row][iCol] += Complex.one;
        final ac = element.ac;
        rhs[row] = ac == null
            ? Complex.zero
            : Complex.fromPolar(ac.amplitude, ac.phaseDeg * math.pi / 180.0);
      case ElementType.vcvs:
        final ctrlNodes = element.control!.voltage!;
        final gain = Complex(element.value);
        addVoltageCoeff(row, a, Complex.one, element.id);
        addVoltageCoeff(row, b, -Complex.one, element.id);
        addVoltageCoeff(row, ctrlNodes[0], -gain, element.id);
        addVoltageCoeff(row, ctrlNodes[1], gain, element.id);
      case ElementType.vccs:
        final ctrlNodes = element.control!.voltage!;
        final gain = Complex(element.value);
        addVoltageCoeff(row, ctrlNodes[0], -gain, element.id);
        addVoltageCoeff(row, ctrlNodes[1], gain, element.id);
        matrix[row][iCol] += Complex.one;
      case ElementType.ccvs:
        final ctrlCol = numNodes + elementIndex[element.control!.current!]!;
        addVoltageCoeff(row, a, Complex.one, element.id);
        addVoltageCoeff(row, b, -Complex.one, element.id);
        matrix[row][ctrlCol] -= Complex(element.value);
      case ElementType.cccs:
        final ctrlCol = numNodes + elementIndex[element.control!.current!]!;
        matrix[row][iCol] += Complex.one;
        matrix[row][ctrlCol] -= Complex(element.value);
      case ElementType.opamp:
        throw StateError('Handled above.');
    }
  }

  final List<Complex> x;
  try {
    x = solveComplexLinearSystem(matrix, rhs);
  } on SingularMatrixException catch (e) {
    final involved = <String>{
      unknownIds[e.pivotColumn],
      for (final rowIdx in e.remainingRows) rowIds[rowIdx],
    }.toList();
    throw SingularCircuit(involved);
  }

  final nodeVoltages = <String, Complex>{ground: Complex.zero};
  for (var i = 0; i < numNodes; i++) {
    nodeVoltages[orderedNodes[i]] = _cleanComplexZero(x[i]);
  }

  const half = Complex(0.5);
  final elementCurrents = <String, Complex>{};
  final elementPowers = <String, Complex>{};
  for (var eIdx = 0; eIdx < numElements; eIdx++) {
    final element = elements[eIdx];
    final current = _cleanComplexZero(x[numNodes + eIdx]);
    final Complex power;
    if (element.type == ElementType.opamp) {
      final vOut = nodeVoltages[element.nodes[2]]!;
      power = -(half * vOut * current.conjugate);
    } else {
      final va = nodeVoltages[element.nodes[0]]!;
      final vb = nodeVoltages[element.nodes[1]]!;
      power = half * (va - vb) * current.conjugate;
    }
    elementCurrents[element.id] = current;
    elementPowers[element.id] = _cleanComplexZero(power);
  }

  return AcSolution(
    omega: omega,
    nodeVoltages: nodeVoltages,
    elementCurrents: elementCurrents,
    elementPowers: elementPowers,
  );
}
