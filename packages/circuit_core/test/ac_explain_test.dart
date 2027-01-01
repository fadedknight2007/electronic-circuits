import 'package:circuit_core/circuit_core.dart';
import 'package:test/test.dart';

const double _tol = 1e-9;

Matcher closeToComplex(Complex expected, [double tol = _tol]) => allOf(
      isA<Complex>(),
      predicate<Complex>(
        (z) =>
            (z.re - expected.re).abs() <= tol &&
            (z.im - expected.im).abs() <= tol,
        'is within $tol of $expected',
      ),
    );

void _checkAcInvariants(Netlist netlist, AcExplanation exp) {
  // Strictly non-decreasing AcStepKind order.
  for (var i = 1; i < exp.steps.length; i++) {
    expect(
      exp.steps[i].kind.index,
      greaterThanOrEqualTo(exp.steps[i - 1].kind.index),
      reason:
          'Step order violated: ${exp.steps[i - 1].kind} before ${exp.steps[i].kind}',
    );
  }

  // Every equation in every step must hold against AcSolution.
  for (final step in exp.steps) {
    if (step.kind == StepKind.controlVariables) continue;
    for (final eq in step.equations) {
      final res = eq.residual(exp.solution);
      expect(
        res.abs,
        lessThanOrEqualTo(_tol),
        reason: 'Step ${step.kind.name} equation residual $res for $eq',
      );
    }
  }

  // Equation-count invariant.
  final nonGroundNodes = <String>{
    for (final e in netlist.elements)
      for (final node in e.nodes)
        if (node != netlist.ground) node,
  };
  final solStep = exp.steps.singleWhere((s) => s.kind == AcStepKind.solution);
  expect(solStep.nodes.length, equals(nonGroundNodes.length));
  expect(
    solStep.equations.length,
    equals(solStep.nodes.length + exp.unknownCurrentElements.length),
  );
  // C, L, and op-amps never appear in unknownCurrentElements.
  for (final id in exp.unknownCurrentElements) {
    final el = netlist.elements.firstWhere((e) => e.id == id);
    expect(el.type, isNot(ElementType.c));
    expect(el.type, isNot(ElementType.l));
    expect(el.type, isNot(ElementType.opamp));
  }
}

double _evalDcTerm(Term term, Solution sol) {
  switch (term) {
    case Constant(:final value):
      return value;
    case NodeVoltage(:final coef, :final node):
      return coef * (sol.nodeVoltages[node] ?? 0.0);
    case ResistorCurrent(:final coef, :final elementId):
      return coef * (sol.elementCurrents[elementId] ?? 0.0);
    case UnknownCurrent(:final coef, :final elementId):
      return coef * (sol.elementCurrents[elementId] ?? 0.0);
    case ControlVariable():
      throw StateError('Unexpected ControlVariable term.');
  }
}

void _checkDcInvariants(Netlist netlist, Explanation exp) {
  for (var i = 1; i < exp.steps.length; i++) {
    expect(
      exp.steps[i].kind.index,
      greaterThanOrEqualTo(exp.steps[i - 1].kind.index),
      reason:
          'Step order violated: ${exp.steps[i - 1].kind} before ${exp.steps[i].kind}',
    );
  }
  for (final step in exp.steps) {
    if (step.kind == StepKind.controlVariables) continue;
    for (final eq in step.equations) {
      final left = eq.left.fold<double>(0.0, (s, t) => s + _evalDcTerm(t, exp.solution));
      final right = eq.right.fold<double>(0.0, (s, t) => s + _evalDcTerm(t, exp.solution));
      expect(
        (left - right).abs(),
        lessThanOrEqualTo(_tol),
        reason: 'Step ${step.kind.name} equation mismatch: $left != $right ($eq)',
      );
    }
  }
  final nonGroundNodes = <String>{
    for (final e in netlist.elements)
      for (final node in e.nodes)
        if (node != netlist.ground) node,
  };
  final solStep = exp.steps.singleWhere((s) => s.kind == StepKind.solution);
  expect(solStep.nodes.length, equals(nonGroundNodes.length));
  expect(
    solStep.equations.length,
    equals(solStep.nodes.length + solStep.elements.length),
  );
}

void main() {
  group('AC explainAc acceptance table', () {
    Netlist rcDivider() => Netlist(
          ground: '0',
          acFrequency: AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec),
          elements: [
            Element(
              id: 'V1',
              type: ElementType.v,
              nodes: const ['1', '0'],
              value: 0,
              ac: AcSource(amplitude: 10, phaseDeg: 0),
            ),
            Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 1000),
            Element(id: 'C1', type: ElementType.c, nodes: const ['2', '0'], value: 1e-6),
          ],
        );

    Netlist activeFilter({bool swap = false}) => Netlist(
          ground: '0',
          acFrequency: AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec),
          elements: [
            Element(
              id: 'V1',
              type: ElementType.v,
              nodes: const ['1', '0'],
              value: 0,
              ac: AcSource(amplitude: 1, phaseDeg: 0),
            ),
            Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 1000),
            Element(id: 'RF', type: ElementType.r, nodes: const ['2', '3'], value: 10000),
            Element(id: 'CF', type: ElementType.c, nodes: const ['2', '3'], value: 1e-7),
            Element(
              id: 'U1',
              type: ElementType.opamp,
              nodes: swap ? const ['2', '0', '3'] : const ['0', '2', '3'],
              value: 0,
            ),
          ],
        );

    test('RC divider ω=1000', () {
      final n = rcDivider();
      final exp = explainAc(n);
      _checkAcInvariants(n, exp);

      final tr = exp.steps.singleWhere((s) => s.kind == AcStepKind.phasorTransform);
      expect(tr.impedances.single.elementId, 'C1');
      expect(tr.impedances.single.impedance, closeToComplex(const Complex(0, -1000)));
      expect(tr.phasorSources.single.elementId, 'V1');
      expect(tr.phasorSources.single.phasor, closeToComplex(const Complex(10, 0)));

      final kcl = exp.steps.where((s) => s.kind == AcStepKind.kcl).toList();
      expect(kcl.length, 1);
      expect(kcl.single.nodes, equals(const ['2']));

      final solStep = exp.steps.singleWhere((s) => s.kind == AcStepKind.solution);
      expect(solStep.equations.length, 2);
      expect(exp.solution.nodeVoltages['2'], closeToComplex(const Complex(5, -5)));
    });

    test('RL circuit ω=1', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 1, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 10, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 3),
          Element(id: 'L1', type: ElementType.l, nodes: const ['2', '0'], value: 4),
        ],
      );
      final exp = explainAc(n);
      _checkAcInvariants(n, exp);

      final tr = exp.steps.singleWhere((s) => s.kind == AcStepKind.phasorTransform);
      expect(tr.impedances.single.impedance, closeToComplex(const Complex(0, 4)));
      expect(exp.solution.nodeVoltages['2'], closeToComplex(const Complex(6.4, 4.8)));
      expect(exp.solution.elementCurrents['R1'], closeToComplex(const Complex(1.2, -1.6)));
    });

    test('RLC series resonance ω=2', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 2, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 10, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 10),
          Element(id: 'L1', type: ElementType.l, nodes: const ['2', '3'], value: 1),
          Element(id: 'C1', type: ElementType.c, nodes: const ['3', '0'], value: 0.25),
        ],
      );
      final exp = explainAc(n);
      _checkAcInvariants(n, exp);

      final tr = exp.steps.singleWhere((s) => s.kind == AcStepKind.phasorTransform);
      expect(tr.impedances[0].impedance, closeToComplex(const Complex(0, 2)));
      expect(tr.impedances[1].impedance, closeToComplex(const Complex(0, -2)));
      expect(exp.steps.where((s) => s.kind == AcStepKind.kcl).length, 2);
      expect(exp.steps.singleWhere((s) => s.kind == AcStepKind.solution).equations.length, 3);
      expect(exp.solution.nodeVoltages['2'], closeToComplex(Complex.zero));
      expect(exp.solution.nodeVoltages['3'], closeToComplex(const Complex(0, -2)));
    });

    test('AC supernode with floating source', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 1, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '2'],
            value: 0,
            ac: AcSource(amplitude: 10, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '0'], value: 10),
          Element(id: 'C1', type: ElementType.c, nodes: const ['2', '0'], value: 0.1),
        ],
      );
      final exp = explainAc(n);
      _checkAcInvariants(n, exp);

      final sn = exp.steps.singleWhere((s) => s.kind == AcStepKind.supernode);
      expect(sn.nodes, equals(const ['1', '2']));
      final kcl = exp.steps.singleWhere((s) => s.kind == AcStepKind.kcl);
      expect(kcl.nodes, equals(const ['1', '2']));
      expect(exp.solution.nodeVoltages['1'], closeToComplex(const Complex(5, 5)));
      expect(exp.solution.nodeVoltages['2'], closeToComplex(const Complex(-5, 5)));
    });

    test('active RC filter ω=1000', () {
      final n = activeFilter();
      final exp = explainAc(n);
      _checkAcInvariants(n, exp);

      final ideal = exp.steps.singleWhere((s) => s.kind == AcStepKind.opampIdeal);
      expect(ideal.equations.single.left, equals(const [AcConstantTerm(Complex.zero)]));
      expect(
        ideal.equations.single.right,
        equals(const [AcNodeVoltageTerm(Complex.one, '2')]),
      );

      final kcl = exp.steps.where((s) => s.kind == AcStepKind.kcl).toList();
      expect(kcl.length, 1);
      expect(kcl.single.nodes, equals(const ['2']));
      expect(kcl.single.elements, equals(const ['R1', 'RF', 'CF']));
      expect(
        exp.steps.where(
          (s) => s.kind == AcStepKind.constraint && s.elements.contains('U1'),
        ),
        isEmpty,
      );

      final out = exp.steps.singleWhere((s) => s.kind == AcStepKind.opampOutput);
      expect(
        out.equations.single.evaluateRight(exp.solution),
        closeToComplex(const Complex(-0.001, 0)),
      );
      expect(exp.solution.nodeVoltages['3'], closeToComplex(const Complex(-5, 5)));
    });

    test('active RC filter with swapped inp/inn', () {
      final n = activeFilter(swap: true);
      final exp = explainAc(n);
      _checkAcInvariants(n, exp);
      expect(exp.solution.nodeVoltages['3'], closeToComplex(const Complex(-5, 5)));
      expect(circuitWarnings(n), equals(const [PositiveFeedback('U1')]));
    });

    test('theveninAc auxiliary circuits explain cleanly', () {
      final n = rcDivider();
      final th = theveninAc(n, plus: '2', minus: '0');

      final openExp = explainAc(th.openCircuit);
      _checkAcInvariants(th.openCircuit, openExp);
      expect(openExp.solution.nodeVoltages['2'], closeToComplex(const Complex(5, -5)));

      final shortExp = explainAc(th.shortCircuit);
      _checkAcInvariants(th.shortCircuit, shortExp);
      expect(shortExp.solution.nodeVoltages['2'], closeToComplex(Complex.zero));
      expect(shortExp.solution.elementCurrents['__isc'], closeToComplex(const Complex(0.01, 0)));

      final testExp = explainAc(th.testSource);
      _checkAcInvariants(th.testSource, testExp);
      expect(testExp.solution.nodeVoltages['2'], closeToComplex(const Complex(500, -500)));
    });

    test('AC CCCS controlled by I(U1) throws ExplainNotSupported; solveAc succeeds', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 1, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 1000),
          Element(id: 'RF', type: ElementType.r, nodes: const ['2', '3'], value: 1000),
          Element(id: 'U1', type: ElementType.opamp, nodes: const ['0', '2', '3'], value: 0),
          Element(
            id: 'F1',
            type: ElementType.cccs,
            nodes: const ['4', '0'],
            value: 2,
            control: Control.current('U1'),
          ),
          Element(id: 'R2', type: ElementType.r, nodes: const ['4', '0'], value: 1000),
        ],
      );
      expect(solveAc(n).nodeVoltages['3'], closeToComplex(const Complex(-1, 0)));
      expect(
        () => explainAc(n),
        throwsA(
          isA<ExplainNotSupported>().having(
            (e) => e.involvedIds,
            'involvedIds',
            equals(const ['U1']),
          ),
        ),
      );
    });

    test('unsolvable ideal LC resonance + CCCS on I(U1) throws SingularCircuit first', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 2, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 10, phaseDeg: 0),
          ),
          Element(id: 'L1', type: ElementType.l, nodes: const ['1', '2'], value: 1),
          Element(id: 'C1', type: ElementType.c, nodes: const ['2', '0'], value: 0.25),
          Element(id: 'U1', type: ElementType.opamp, nodes: const ['1', '0', '3'], value: 0),
          Element(id: 'RL', type: ElementType.r, nodes: const ['3', '0'], value: 1000),
          Element(
            id: 'F1',
            type: ElementType.cccs,
            nodes: const ['4', '0'],
            value: 1,
            control: Control.current('U1'),
          ),
          Element(id: 'R2', type: ElementType.r, nodes: const ['4', '0'], value: 1000),
        ],
      );
      expect(() => explainAc(n), throwsA(isA<SingularCircuit>()));
    });
  });

  group('DC steady-state C/L explain acceptance table', () {
    test('DC RC circuit emits dcSteadyState and skips C in KCL', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: const ['1', '0'], value: 10),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 1000),
          Element(id: 'C1', type: ElementType.c, nodes: const ['2', '0'], value: 1e-6),
        ],
      );
      final exp = explain(n);
      _checkDcInvariants(n, exp);

      final ss = exp.steps.singleWhere((s) => s.kind == StepKind.dcSteadyState);
      expect(ss.elements, equals(const ['C1']));
      final kcl = exp.steps.singleWhere((s) => s.kind == StepKind.kcl);
      expect(kcl.elements, equals(const ['R1']));
      expect(exp.steps.singleWhere((s) => s.kind == StepKind.solution).equations.length, 2);
      expect(exp.solution.nodeVoltages['2'], closeTo(10.0, _tol));
      expect(exp.solution.elementCurrents['C1'], closeTo(0.0, _tol));
    });

    test('DC RL circuit emits dcSteadyState and no duplicate constraint for L1', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: const ['1', '0'], value: 10),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 5),
          Element(id: 'L1', type: ElementType.l, nodes: const ['2', '0'], value: 1e-3),
        ],
      );
      final exp = explain(n);
      _checkDcInvariants(n, exp);

      expect(exp.steps.where((s) => s.kind == StepKind.kcl), isEmpty);
      expect(
        exp.steps.where(
          (s) => s.kind == StepKind.constraint && s.elements.contains('L1'),
        ),
        isEmpty,
      );
      expect(exp.steps.singleWhere((s) => s.kind == StepKind.solution).equations.length, 2);
      expect(exp.solution.nodeVoltages['2'], closeTo(0.0, _tol));
      expect(exp.solution.elementCurrents['L1'], closeTo(2.0, _tol));
    });

    test('DC floating inductor forms supernode {2, 3}', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: const ['1', '0'], value: 10),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 5),
          Element(id: 'L1', type: ElementType.l, nodes: const ['2', '3'], value: 1e-3),
          Element(id: 'R2', type: ElementType.r, nodes: const ['3', '0'], value: 5),
        ],
      );
      final exp = explain(n);
      _checkDcInvariants(n, exp);

      final sn = exp.steps.singleWhere((s) => s.kind == StepKind.supernode);
      expect(sn.nodes, equals(const ['2', '3']));
      expect(exp.steps.singleWhere((s) => s.kind == StepKind.solution).equations.length, 3);
      expect(exp.solution.nodeVoltages['2'], closeTo(5.0, _tol));
      expect(exp.solution.nodeVoltages['3'], closeTo(5.0, _tol));
      expect(exp.solution.elementCurrents['L1'], closeTo(1.0, _tol));
    });

    test('DC CCCS controlled by I(L1) puts L1 in unknownCurrentElements', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: const ['1', '0'], value: 10),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 5),
          Element(id: 'L1', type: ElementType.l, nodes: const ['2', '0'], value: 1e-3),
          Element(
            id: 'F1',
            type: ElementType.cccs,
            nodes: const ['3', '0'],
            value: 2,
            control: Control.current('L1'),
          ),
          Element(id: 'R2', type: ElementType.r, nodes: const ['3', '0'], value: 10),
        ],
      );
      final exp = explain(n);
      _checkDcInvariants(n, exp);

      final solStep = exp.steps.singleWhere((s) => s.kind == StepKind.solution);
      expect(solStep.elements, contains('L1'));
    });

    test('AC netlist passed to DC explain throws AcCircuit', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 1, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 1, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '0'], value: 10),
        ],
      );
      expect(() => explain(n), throwsA(isA<AcCircuit>()));
    });
  });
}
