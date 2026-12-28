import 'dart:math';

import 'package:circuit_core/circuit_core.dart';
import 'package:circuit_core/src/solver/gaussian.dart';
import 'package:test/test.dart';

const double tol = 1e-9;

Element _el(
  String id,
  ElementType type,
  String a,
  String b,
  double value, {
  Control? control,
}) =>
    Element(
      id: id,
      type: type,
      nodes: [a, b],
      value: value,
      control: control,
    );

double _evalTerms(
  List<Term> terms,
  Map<String, Element> byId,
  Solution solution,
) {
  var sum = 0.0;
  for (final term in terms) {
    switch (term) {
      case Constant(:final value):
        sum += value;
      case NodeVoltage(:final coef, :final node):
        sum += coef * solution.nodeVoltages[node]!;
      case ResistorCurrent(
          :final coef,
          :final from,
          :final to,
          :final elementId
        ):
        final r = byId[elementId]!.value;
        sum += coef *
            (solution.nodeVoltages[from]! - solution.nodeVoltages[to]!) /
            r;
      case UnknownCurrent(:final coef, :final elementId):
        sum += coef * solution.elementCurrents[elementId]!;
      case ControlVariable():
        fail('Unexpected ControlVariable outside controlVariables step: $term');
    }
  }
  return sum;
}

void _stampTerms(
  List<Term> terms,
  double sign,
  String ground,
  Map<String, Element> byId,
  Map<String, int> nodeIdx,
  Map<String, int> curIdx,
  List<double> row,
  void Function(double delta) addRhs,
) {
  for (final term in terms) {
    switch (term) {
      case Constant(:final value):
        addRhs(-sign * value);
      case NodeVoltage(:final coef, :final node):
        if (node != ground) {
          row[nodeIdx[node]!] += sign * coef;
        }
      case ResistorCurrent(
          :final coef,
          :final from,
          :final to,
          :final elementId
        ):
        final g = sign * coef / byId[elementId]!.value;
        if (from != ground) {
          row[nodeIdx[from]!] += g;
        }
        if (to != ground) {
          row[nodeIdx[to]!] -= g;
        }
      case UnknownCurrent(:final coef, :final elementId):
        row[curIdx[elementId]!] += sign * coef;
      case ControlVariable():
        fail('Unexpected ControlVariable in solution system: $term');
    }
  }
}

Explanation _verifyExplanation(Netlist netlist) {
  final expected = solve(netlist);
  final explanation = explain(netlist);
  final sol = explanation.solution;
  final byId = <String, Element>{for (final e in netlist.elements) e.id: e};

  expect(sol.nodeVoltages, equals(expected.nodeVoltages));
  expect(sol.elementCurrents, equals(expected.elementCurrents));
  expect(sol.elementPowers, equals(expected.elementPowers));

  // Steps must be in strictly increasing StepKind order and non-empty.
  var prevOrder = -1;
  for (final step in explanation.steps) {
    expect(step.kind.index, greaterThanOrEqualTo(prevOrder));
    prevOrder = step.kind.index;
    expect(
      step.nodes.isNotEmpty ||
          step.elements.isNotEmpty ||
          step.equations.isNotEmpty,
      isTrue,
      reason: 'Empty step: ${step.kind}',
    );
  }

  for (final step in explanation.steps) {
    if (step.kind == StepKind.controlVariables) {
      for (final eq in step.equations) {
        expect(eq.left.length, 1);
        final ctrlVar = eq.left.single as ControlVariable;
        final element = byId[ctrlVar.elementId]!;
        final control = element.control!;
        final expectedCtrlValue = control.isVoltage
            ? sol.nodeVoltages[control.voltage![0]]! -
                sol.nodeVoltages[control.voltage![1]]!
            : sol.elementCurrents[control.current!]!;
        final actual = _evalTerms(eq.right, byId, sol);
        expect(
          actual,
          closeTo(expectedCtrlValue, tol),
          reason: 'ControlVariable(${ctrlVar.elementId}) mismatch',
        );
      }
      continue;
    }

    for (final eq in step.equations) {
      final lhs = _evalTerms(eq.left, byId, sol);
      final rhs = _evalTerms(eq.right, byId, sol);
      expect(
        lhs - rhs,
        closeTo(0.0, tol),
        reason: 'Non-zero residual in step ${step.kind}: $eq',
      );
    }
  }

  // Solve the system from the solution step with existing Gaussian solver.
  final solSteps =
      explanation.steps.where((s) => s.kind == StepKind.solution).toList();
  expect(solSteps.length, 1);
  final solStep = solSteps.single;

  final numNodes = solStep.nodes.length;
  final numCurrents = solStep.elements.length;
  final n = numNodes + numCurrents;
  expect(
    solStep.equations.length,
    n,
    reason: 'System must be square ($n unknowns)',
  );

  final nodeIdx = <String, int>{
    for (var i = 0; i < numNodes; i++) solStep.nodes[i]: i,
  };
  final curIdx = <String, int>{
    for (var i = 0; i < numCurrents; i++) solStep.elements[i]: numNodes + i,
  };

  final matrix = List<List<double>>.generate(
    n,
    (_) => List<double>.filled(n, 0.0),
  );
  final rhs = List<double>.filled(n, 0.0);

  for (var r = 0; r < n; r++) {
    final eq = solStep.equations[r];
    final row = matrix[r];
    var b = 0.0;
    _stampTerms(
      eq.left,
      1.0,
      netlist.ground,
      byId,
      nodeIdx,
      curIdx,
      row,
      (d) => b += d,
    );
    _stampTerms(
      eq.right,
      -1.0,
      netlist.ground,
      byId,
      nodeIdx,
      curIdx,
      row,
      (d) => b += d,
    );
    rhs[r] = b;
  }

  final x = solveLinearSystem(matrix, rhs);
  for (var i = 0; i < numNodes; i++) {
    final node = solStep.nodes[i];
    expect(
      x[i],
      closeTo(sol.nodeVoltages[node]!, tol),
      reason: 'Node voltage mismatch at "$node"',
    );
  }
  for (var i = 0; i < numCurrents; i++) {
    final id = solStep.elements[i];
    expect(
      x[numNodes + i],
      closeTo(sol.elementCurrents[id]!, tol),
      reason: 'Unknown current mismatch at "$id"',
    );
  }

  return explanation;
}

Netlist _randomNetlist(Random rng) {
  final ground = rng.nextBool() ? '0' : 'GND';
  final nodeCount = 3 + rng.nextInt(4); // 3..6 nodes including ground
  final nodes = <String>[ground, for (var i = 1; i < nodeCount; i++) '$i'];
  final elemCount = nodeCount + 1 + rng.nextInt(5);

  final elements = <Element>[];
  final usedNodes = <String>{ground};
  String pickNode() => nodes[rng.nextInt(nodes.length)];
  (String, String) pickPair() {
    final a = pickNode();
    var b = pickNode();
    while (b == a) {
      b = pickNode();
    }
    return (a, b);
  }

  (String, String) pickUsedPair() {
    final pool = usedNodes.toList();
    if (pool.length < 2) {
      return (ground, ground);
    }
    final p = pool[rng.nextInt(pool.length)];
    var n = pool[rng.nextInt(pool.length)];
    while (n == p) {
      n = pool[rng.nextInt(pool.length)];
    }
    return (p, n);
  }

  final nonZeroGains = <double>[-3, -2, -1.5, -0.5, 0.5, 1.5, 2, 3];
  double pickGain() => nonZeroGains[rng.nextInt(nonZeroGains.length)];

  // Ensure enough base elements exist before dependent sources pick controls.
  for (var idx = 0; idx < elemCount; idx++) {
    final (a, b) = pickPair();
    usedNodes
      ..add(a)
      ..add(b);
    final id = 'E$idx';
    final roll = idx < 2 ? rng.nextInt(3) : rng.nextInt(7);
    switch (roll) {
      case 0:
        elements.add(
          _el(id, ElementType.r, a, b, (1 + rng.nextInt(20)).toDouble()),
        );
      case 1:
        elements.add(
          _el(id, ElementType.v, a, b, (-10 + rng.nextInt(21)).toDouble()),
        );
      case 2:
        elements.add(
          _el(id, ElementType.i, a, b, (-5 + rng.nextInt(11)).toDouble()),
        );
      case 3:
        final (vp, vn) = pickUsedPair();
        elements.add(
          _el(
            id,
            ElementType.vcvs,
            a,
            b,
            pickGain(),
            control: Control.voltage([vp, vn]),
          ),
        );
      case 4:
        final (vp, vn) = pickUsedPair();
        elements.add(
          _el(
            id,
            ElementType.vccs,
            a,
            b,
            pickGain(),
            control: Control.voltage([vp, vn]),
          ),
        );
      case 5:
        final ctrlId = elements[rng.nextInt(elements.length)].id;
        elements.add(
          _el(
            id,
            ElementType.ccvs,
            a,
            b,
            pickGain(),
            control: Control.current(ctrlId),
          ),
        );
      case 6:
        final ctrlId = elements[rng.nextInt(elements.length)].id;
        elements.add(
          _el(
            id,
            ElementType.cccs,
            a,
            b,
            pickGain(),
            control: Control.current(ctrlId),
          ),
        );
    }
  }

  return Netlist(version: 1, ground: ground, elements: elements);
}

void main() {
  group('explain on Ticket 1B fixtures', () {
    test('#1 voltage divider', () {
      _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('V1', ElementType.v, '1', '0', 10),
            _el('R1', ElementType.r, '1', '2', 2000),
            _el('R2', ElementType.r, '2', '0', 3000),
          ],
        ),
      );
    });

    test('#2 current source and resistor', () {
      _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('I1', ElementType.i, '0', '1', 2),
            _el('R1', ElementType.r, '1', '0', 5),
          ],
        ),
      );
    });

    test('#3 divider driving VCVS', () {
      _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('V1', ElementType.v, '1', '0', 10),
            _el('R1', ElementType.r, '1', '2', 1000),
            _el('R2', ElementType.r, '2', '0', 1000),
            _el(
              'E1',
              ElementType.vcvs,
              '3',
              '0',
              2,
              control: Control.voltage(['2', '0']),
            ),
            _el('R3', ElementType.r, '3', '0', 1000),
          ],
        ),
      );
    });

    test('#4 CCCS driven by resistor current', () {
      _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('V1', ElementType.v, '1', '0', 10),
            _el('R1', ElementType.r, '1', '0', 5),
            _el(
              'F1',
              ElementType.cccs,
              '0',
              '2',
              3,
              control: Control.current('R1'),
            ),
            _el('R2', ElementType.r, '2', '0', 4),
          ],
        ),
      );
    });

    test('#5 supernode step kinds and consistency', () {
      final explanation = _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('I1', ElementType.i, '0', '1', 2),
            _el('V1', ElementType.v, '1', '2', 6),
            _el('R1', ElementType.r, '1', '0', 2),
            _el('R2', ElementType.r, '2', '0', 4),
          ],
        ),
      );

      expect(
        explanation.steps.map((s) => s.kind).toList(),
        equals([
          StepKind.reference,
          StepKind.supernode,
          StepKind.kcl,
          StepKind.constraint,
          StepKind.solution,
          StepKind.results,
        ]),
      );
      final supernode =
          explanation.steps.singleWhere((s) => s.kind == StepKind.supernode);
      expect(supernode.equations, isEmpty);
    });

    test('#6 CCVS driving VCCS', () {
      _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('V1', ElementType.v, '1', '0', 10),
            _el('R1', ElementType.r, '1', '0', 5),
            _el(
              'H1',
              ElementType.ccvs,
              '2',
              '0',
              3,
              control: Control.current('R1'),
            ),
            _el(
              'G1',
              ElementType.vccs,
              '0',
              '3',
              0.5,
              control: Control.voltage(['2', '0']),
            ),
            _el('R2', ElementType.r, '3', '0', 2),
          ],
        ),
      );
    });
  });

  group('explain edge cases', () {
    test('supernode containing ground', () {
      final explanation = _verifyExplanation(
        Netlist(
          version: 1,
          ground: 'GND',
          elements: [
            _el('V1', ElementType.v, '1', 'GND', 10),
            _el('V2', ElementType.v, '2', '1', 5),
            _el('R1', ElementType.r, '2', '3', 10),
            _el('R2', ElementType.r, '3', 'GND', 20),
          ],
        ),
      );

      expect(
        explanation.steps.any((s) => s.kind == StepKind.supernode),
        isFalse,
      );
      final known = explanation.steps
          .singleWhere((s) => s.kind == StepKind.knownVoltages);
      expect(known.nodes, equals(['1', '2']));
    });

    test('two V sources in series away from ground', () {
      final explanation = _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('I1', ElementType.i, '0', '1', 2),
            _el('V1', ElementType.v, '1', '2', 3),
            _el('V2', ElementType.v, '2', '3', 4),
            _el('R1', ElementType.r, '1', '0', 2),
            _el('R2', ElementType.r, '3', '0', 4),
          ],
        ),
      );

      final supernode =
          explanation.steps.singleWhere((s) => s.kind == StepKind.supernode);
      expect(supernode.nodes, equals(['1', '2', '3']));
      expect(supernode.elements, equals(['V1', 'V2']));
    });

    test('resistor inside a supernode is omitted from KCL', () {
      final explanation = _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('I1', ElementType.i, '0', '1', 2),
            _el('V1', ElementType.v, '1', '2', 6),
            _el('R_INT', ElementType.r, '1', '2', 3),
            _el('R1', ElementType.r, '1', '0', 2),
            _el('R2', ElementType.r, '2', '0', 4),
          ],
        ),
      );

      final kcl = explanation.steps.singleWhere((s) => s.kind == StepKind.kcl);
      expect(kcl.elements, isNot(contains('R_INT')));
      expect(kcl.elements, equals(['I1', 'R1', 'R2']));
    });

    test('CCVS controlled by a V source current', () {
      final explanation = _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('V1', ElementType.v, '1', '0', 10),
            _el('R1', ElementType.r, '1', '0', 5),
            _el(
              'H1',
              ElementType.ccvs,
              '2',
              '0',
              3,
              control: Control.current('V1'),
            ),
            _el('R2', ElementType.r, '2', '0', 2),
          ],
        ),
      );

      final solStep =
          explanation.steps.singleWhere((s) => s.kind == StepKind.solution);
      expect(solStep.elements, equals(['V1']));
    });

    test('CCCS controlled by a VCCS', () {
      _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('V1', ElementType.v, '1', '0', 10),
            _el('R1', ElementType.r, '1', '0', 5),
            _el(
              'G1',
              ElementType.vccs,
              '0',
              '2',
              0.5,
              control: Control.voltage(['1', '0']),
            ),
            _el('R2', ElementType.r, '2', '0', 2),
            _el(
              'F1',
              ElementType.cccs,
              '0',
              '3',
              2,
              control: Control.current('G1'),
            ),
            _el('R3', ElementType.r, '3', '0', 4),
          ],
        ),
      );
    });

    test('CCCS cycle adds UnknownCurrent and defining equation', () {
      final explanation = _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('V1', ElementType.v, '1', '0', 10),
            _el('R1', ElementType.r, '1', '0', 5),
            _el(
              'F1',
              ElementType.cccs,
              '0',
              '2',
              0.5,
              control: Control.current('F2'),
            ),
            _el('R2', ElementType.r, '2', '0', 4),
            _el(
              'F2',
              ElementType.cccs,
              '0',
              '3',
              0.5,
              control: Control.current('F1'),
            ),
            _el('R3', ElementType.r, '3', '0', 4),
          ],
        ),
      );

      final solStep =
          explanation.steps.singleWhere((s) => s.kind == StepKind.solution);
      expect(solStep.elements.length, 1);
      expect(solStep.elements.single, anyOf('F1', 'F2'));
    });

    test('orders nodes numerically then by name', () {
      final explanation = _verifyExplanation(
        Netlist(
          version: 1,
          ground: '0',
          elements: [
            _el('V1', ElementType.v, '10', '0', 10),
            _el('R1', ElementType.r, '10', '2', 5),
            _el('R2', ElementType.r, '2', '0', 5),
            _el('R3', ElementType.r, '02', '0', 5),
            _el('R4', ElementType.r, '02', 'a', 5),
            _el('R5', ElementType.r, 'a', '0', 5),
          ],
        ),
      );

      final solStep =
          explanation.steps.singleWhere((s) => s.kind == StepKind.solution);
      expect(solStep.nodes, equals(['02', '2', '10', 'a']));
    });

    test('forwards solver errors from explain', () {
      final netlist = Netlist(
        version: 1,
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '2', 5),
          _el('R1', ElementType.r, '1', '2', 10),
        ],
      );
      expect(() => explain(netlist), throwsA(isA<NoGround>()));
    });
  });

  group('explain randomized circuits', () {
    test('verifies 200 solvable random circuits with fixed seed', () {
      final rng = Random(42);
      var solvedCount = 0;
      var attempts = 0;

      while (solvedCount < 200 && attempts < 20000) {
        attempts++;
        final netlist = _randomNetlist(rng);
        try {
          solve(netlist);
        } on CircuitError {
          continue;
        }
        _verifyExplanation(netlist);
        solvedCount++;
      }

      expect(solvedCount, 200);
    });
  });
}
