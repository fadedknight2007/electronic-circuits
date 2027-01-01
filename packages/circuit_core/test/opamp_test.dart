import 'dart:convert';

import 'package:circuit_core/circuit_core.dart';
import 'package:test/test.dart';

const double _tol = 1e-9;

double _totalPower(Solution sol) =>
    sol.elementPowers.values.fold<double>(0.0, (sum, p) => sum + p);

Netlist _inverting({bool swapInputs = false}) => Netlist(
      ground: '0',
      elements: [
        Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 1.0),
        Element(id: 'R1', type: ElementType.r, nodes: ['1', '2'], value: 1000.0),
        Element(
          id: 'RF',
          type: ElementType.r,
          nodes: ['2', '3'],
          value: 10000.0,
        ),
        Element(id: 'RL', type: ElementType.r, nodes: ['3', '0'], value: 2000.0),
        Element(
          id: 'U1',
          type: ElementType.opamp,
          nodes: swapInputs ? ['2', '0', '3'] : ['0', '2', '3'],
          value: 0.0,
        ),
      ],
    );

void main() {
  group('Ideal op-amp acceptance tests', () {
    test('inverting amplifier', () {
      final n = _inverting();
      final sol = solve(n);

      expect(sol.nodeVoltages['3'], closeTo(-10.0, _tol));
      expect(sol.elementCurrents['U1'], closeTo(-0.006, _tol));
      expect(sol.elementPowers['U1'], closeTo(-0.06, _tol));
      expect(_totalPower(sol), closeTo(0.0, _tol));
      expect(circuitWarnings(n), isEmpty);
    });

    test('non-inverting amplifier', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 2.0),
          Element(
            id: 'R1',
            type: ElementType.r,
            nodes: ['2', '0'],
            value: 1000.0,
          ),
          Element(
            id: 'RF',
            type: ElementType.r,
            nodes: ['3', '2'],
            value: 3000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['1', '2', '3'],
            value: 0.0,
          ),
        ],
      );
      final sol = solve(n);

      expect(sol.nodeVoltages['3'], closeTo(8.0, _tol));
      expect(sol.elementCurrents['U1'], closeTo(0.002, _tol));
      expect(sol.elementPowers['U1'], closeTo(-0.016, _tol));
      expect(_totalPower(sol), closeTo(0.0, _tol));
      expect(circuitWarnings(n), isEmpty);
    });

    test('voltage follower', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 5.0),
          Element(
            id: 'RL',
            type: ElementType.r,
            nodes: ['2', '0'],
            value: 1000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['1', '2', '2'],
            value: 0.0,
          ),
        ],
      );
      final sol = solve(n);

      expect(sol.nodeVoltages['2'], closeTo(5.0, _tol));
      expect(sol.elementCurrents['U1'], closeTo(0.005, _tol));
      expect(_totalPower(sol), closeTo(0.0, _tol));
      expect(circuitWarnings(n), isEmpty);
    });

    test('summing amplifier', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 1.0),
          Element(id: 'V2', type: ElementType.v, nodes: ['2', '0'], value: 2.0),
          Element(
            id: 'R1',
            type: ElementType.r,
            nodes: ['1', '3'],
            value: 1000.0,
          ),
          Element(
            id: 'R2',
            type: ElementType.r,
            nodes: ['2', '3'],
            value: 1000.0,
          ),
          Element(
            id: 'RF',
            type: ElementType.r,
            nodes: ['3', '4'],
            value: 1000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['0', '3', '4'],
            value: 0.0,
          ),
        ],
      );
      final sol = solve(n);

      expect(sol.nodeVoltages['4'], closeTo(-3.0, _tol));
      expect(_totalPower(sol), closeTo(0.0, _tol));
      expect(circuitWarnings(n), isEmpty);
    });

    test('inverting with swapped inp and inn emits PositiveFeedback', () {
      final normal = solve(_inverting());
      final swappedNetlist = _inverting(swapInputs: true);
      final swapped = solve(swappedNetlist);

      expect(swapped.nodeVoltages.keys, equals(normal.nodeVoltages.keys));
      for (final node in normal.nodeVoltages.keys) {
        expect(
          swapped.nodeVoltages[node],
          closeTo(normal.nodeVoltages[node]!, _tol),
        );
      }
      expect(
        circuitWarnings(swappedNetlist),
        equals(const [PositiveFeedback('U1')]),
      );
    });

    test('inverting Thevenin port (3,0) excluding RL', () {
      final res = thevenin(
        _inverting(),
        plus: '3',
        minus: '0',
        exclude: const {'RL'},
      );

      expect(res.vth, closeTo(-10.0, _tol));
      expect(res.isc, isNull);
      expect(res.rth, closeTo(0.0, _tol));
    });

    test('open-loop op-amp throws SingularCircuit', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 1.0),
          Element(
            id: 'RL',
            type: ElementType.r,
            nodes: ['2', '0'],
            value: 1000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['1', '0', '2'],
            value: 0.0,
          ),
        ],
      );

      expect(() => solve(n), throwsA(isA<SingularCircuit>()));
    });

    test('op-amp output tied to ground throws VoltageSourceLoop with U1', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 1.0),
          Element(
            id: 'R1',
            type: ElementType.r,
            nodes: ['1', '0'],
            value: 1000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['1', '0', '0'],
            value: 0.0,
          ),
        ],
      );

      expect(
        () => solve(n),
        throwsA(
          isA<VoltageSourceLoop>().having(
            (e) => e.involvedIds,
            'involvedIds',
            contains('U1'),
          ),
        ),
      );
    });
  });

  group('Op-amp model, JSON, toNetlist, validation, and explain', () {
    test('JSON round-trip for Schematic and Netlist with op-amp', () {
      final schematic = Schematic(
        parts: [
          SchematicPart(
            id: 'V1',
            type: PartType.v,
            pins: const [GridPoint(0, 0), GridPoint(0, 4)],
            value: 1.0,
          ),
          SchematicPart(
            id: 'R1',
            type: PartType.r,
            pins: const [GridPoint(2, 0), GridPoint(4, 0)],
            value: 1000.0,
          ),
          SchematicPart(
            id: 'RF',
            type: PartType.r,
            pins: const [GridPoint(4, 0), GridPoint(8, 2)],
            value: 1000.0,
          ),
          SchematicPart(
            id: 'U1',
            type: PartType.opamp,
            pins: const [GridPoint(4, 4), GridPoint(4, 2), GridPoint(8, 2)],
          ),
          SchematicPart(
            id: 'G',
            type: PartType.gnd,
            pins: const [GridPoint(0, 4)],
          ),
        ],
        wires: const [
          [GridPoint(0, 0), GridPoint(2, 0)],
          [GridPoint(0, 4), GridPoint(4, 4)],
          [GridPoint(4, 0), GridPoint(4, 2)],
        ],
      );

      final u1Part = schematic.parts.firstWhere((p) => p.id == 'U1');
      expect(u1Part.value, isNull);
      expect(u1Part.toJson().containsKey('value'), isFalse);
      expect(schematic.missingValueIds, isEmpty);

      final roundTrippedSchematic = Schematic.fromJson(
        jsonDecode(jsonEncode(schematic.toJson())),
      );
      expect(roundTrippedSchematic, equals(schematic));

      final netlist = toNetlist(schematic).netlist;
      final u1Elem = netlist.elements.firstWhere((e) => e.id == 'U1');
      expect(u1Elem.value, 0.0);
      expect(u1Elem.toJson().containsKey('value'), isFalse);
      expect(u1Elem.nodes.length, 3);

      final roundTrippedNetlist = Netlist.fromJson(
        jsonDecode(jsonEncode(netlist.toJson())),
      );
      expect(roundTrippedNetlist, equals(netlist));

      final sol = solve(netlist);
      expect(sol.nodeVoltages[u1Elem.nodes[2]], closeTo(-1.0, _tol));
    });

    test('value on OPAMP part and element is rejected', () {
      expect(
        () => SchematicPart(
          id: 'U1',
          type: PartType.opamp,
          pins: const [GridPoint(0, 0), GridPoint(0, 1), GridPoint(1, 0)],
          value: 5.0,
        ),
        throwsFormatException,
      );
      expect(
        () => SchematicPart.fromJson({
          'id': 'U1',
          'type': 'OPAMP',
          'pins': [
            [0, 0],
            [0, 1],
            [1, 0],
          ],
          'value': 0,
        }),
        throwsFormatException,
      );
      expect(
        () => Element(
          id: 'U1',
          type: ElementType.opamp,
          nodes: const ['1', '2', '3'],
          value: 1.0,
        ),
        throwsFormatException,
      );
      expect(
        () => Element.fromJson({
          'id': 'U1',
          'type': 'OPAMP',
          'nodes': ['1', '2', '3'],
          'value': 0,
        }),
        throwsFormatException,
      );
    });

    test('implicit op-amp ground edge does not satisfy NoGround', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(
            id: 'R1',
            type: ElementType.r,
            nodes: const ['1', '2'],
            value: 1000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: const ['1', '2', '3'],
            value: 0.0,
          ),
        ],
      );

      expect(() => solve(n), throwsA(isA<NoGround>()));
    });

    test(
      'Thevenin port touching only op-amp output and dependent-source control '
      'does not throw FormatException',
      () {
        final n = Netlist(
          ground: '0',
          elements: [
            Element(
              id: 'V1',
              type: ElementType.v,
              nodes: const ['1', '0'],
              value: 2.0,
            ),
            Element(
              id: 'R1',
              type: ElementType.r,
              nodes: const ['1', '2'],
              value: 1000.0,
            ),
            Element(
              id: 'U1',
              type: ElementType.opamp,
              nodes: const ['1', '2', '3'],
              value: 0.0,
            ),
            Element(
              id: 'E1',
              type: ElementType.vcvs,
              nodes: const ['2', '0'],
              value: 1.0,
              control: Control.voltage(const ['3', '0']),
            ),
          ],
        );

        final res = thevenin(n, plus: '3', minus: '0');
        expect(res.vth, closeTo(2.0, _tol));
        expect(res.isc, isNull);
        expect(res.rth, closeTo(0.0, _tol));
      },
    );

    test('circuitWarnings returns empty when out is ground', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 1.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: const ['1', '0', '0'],
            value: 0.0,
          ),
        ],
      );

      expect(circuitWarnings(n), isEmpty);
    });
  });

  group('Op-amp explain acceptance tests (M1-B)', () {
    double evalTerm(Term term, Solution sol) {
      switch (term) {
        case Constant(:final value):
          return value;
        case NodeVoltage(:final coef, :final node):
          return coef * sol.nodeVoltages[node]!;
        case ResistorCurrent(:final coef, :final from, :final to, :final elementId):
          final vDiff = sol.nodeVoltages[from]! - sol.nodeVoltages[to]!;
          final i = sol.elementCurrents[elementId]!;
          expect(i.abs() > 0 || vDiff == 0.0, isTrue);
          return coef * i * (from == from ? 1.0 : 1.0);
        case UnknownCurrent(:final coef, :final elementId):
          return coef * sol.elementCurrents[elementId]!;
        case ControlVariable():
          throw StateError('Unexpected ControlVariable term.');
      }
    }

    double evalTerms(List<Term> terms, Solution sol) =>
        terms.fold<double>(0.0, (sum, t) => sum + evalTerm(t, sol));

    void checkInvariants(Netlist netlist, Explanation exp) {
      // Strictly non-decreasing StepKind order.
      for (var i = 1; i < exp.steps.length; i++) {
        expect(
          exp.steps[i].kind.index,
          greaterThanOrEqualTo(exp.steps[i - 1].kind.index),
          reason:
              'Step order violated: ${exp.steps[i - 1].kind} before ${exp.steps[i].kind}',
        );
      }

      // Equation count invariant: system equations = non-ground nodes + unknown currents.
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
      // Op-amps must not appear in unknownCurrentElements.
      final opampIds = {
        for (final e in netlist.elements)
          if (e.type == ElementType.opamp) e.id,
      };
      expect(solStep.elements.any(opampIds.contains), isFalse);
      // No constraint step for any op-amp.
      final constraintSteps =
          exp.steps.where((s) => s.kind == StepKind.constraint);
      for (final step in constraintSteps) {
        expect(step.elements.any(opampIds.contains), isFalse);
      }
    }

    test('inverting amplifier explain steps and opampOutput evaluation', () {
      final n = _inverting();
      final exp = explain(n);
      checkInvariants(n, exp);

      expect(
        exp.steps.map((s) => s.kind).toList(),
        equals([
          StepKind.reference,
          StepKind.knownVoltages,
          StepKind.opampIdeal,
          StepKind.kcl,
          StepKind.constraint,
          StepKind.solution,
          StepKind.opampOutput,
          StepKind.results,
        ]),
      );

      final ideal = exp.steps.singleWhere((s) => s.kind == StepKind.opampIdeal);
      expect(ideal.nodes, equals(const ['0', '2', '3']));
      expect(ideal.elements, equals(const ['U1']));
      expect(ideal.equations.single.left, equals(const [Constant(0.0)]));
      expect(
        ideal.equations.single.right,
        equals(const [NodeVoltage(1.0, '2')]),
      );

      final kclSteps = exp.steps.where((s) => s.kind == StepKind.kcl).toList();
      expect(kclSteps.length, 1);
      expect(kclSteps.single.nodes, equals(const ['2']));
      expect(kclSteps.single.elements, equals(const ['R1', 'RF']));

      final outStep =
          exp.steps.singleWhere((s) => s.kind == StepKind.opampOutput);
      expect(outStep.nodes, equals(const ['3']));
      expect(outStep.elements, equals(const ['U1']));
      expect(
        outStep.equations.single.left,
        equals(const [UnknownCurrent(1.0, 'U1')]),
      );
      expect(
        outStep.equations.single.right,
        equals(const [
          ResistorCurrent(coef: -1.0, from: '2', to: '3', elementId: 'RF'),
          ResistorCurrent(coef: 1.0, from: '3', to: '0', elementId: 'RL'),
        ]),
      );
      expect(
        evalTerms(outStep.equations.single.right, exp.solution),
        closeTo(-0.006, _tol),
      );
    });

    test('non-inverting amplifier explain steps', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 2.0),
          Element(
            id: 'R1',
            type: ElementType.r,
            nodes: ['2', '0'],
            value: 1000.0,
          ),
          Element(
            id: 'RF',
            type: ElementType.r,
            nodes: ['3', '2'],
            value: 3000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['1', '2', '3'],
            value: 0.0,
          ),
        ],
      );
      final exp = explain(n);
      checkInvariants(n, exp);

      final ideal = exp.steps.singleWhere((s) => s.kind == StepKind.opampIdeal);
      expect(
        ideal.equations.single.left,
        equals(const [NodeVoltage(1.0, '1')]),
      );
      expect(
        ideal.equations.single.right,
        equals(const [NodeVoltage(1.0, '2')]),
      );

      final kclSteps = exp.steps.where((s) => s.kind == StepKind.kcl).toList();
      expect(kclSteps.length, 1);
      expect(kclSteps.single.nodes, equals(const ['2']));
    });

    test('voltage follower has no KCL step and 2 system equations', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 5.0),
          Element(
            id: 'RL',
            type: ElementType.r,
            nodes: ['2', '0'],
            value: 1000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['1', '2', '2'],
            value: 0.0,
          ),
        ],
      );
      final exp = explain(n);
      checkInvariants(n, exp);

      expect(exp.steps.where((s) => s.kind == StepKind.kcl), isEmpty);
      final solStep = exp.steps.singleWhere((s) => s.kind == StepKind.solution);
      expect(solStep.equations.length, 2);
    });

    test('summing amplifier has single KCL step for node 3', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 1.0),
          Element(id: 'V2', type: ElementType.v, nodes: ['2', '0'], value: 2.0),
          Element(
            id: 'R1',
            type: ElementType.r,
            nodes: ['1', '3'],
            value: 1000.0,
          ),
          Element(
            id: 'R2',
            type: ElementType.r,
            nodes: ['2', '3'],
            value: 1000.0,
          ),
          Element(
            id: 'RF',
            type: ElementType.r,
            nodes: ['3', '4'],
            value: 1000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['0', '3', '4'],
            value: 0.0,
          ),
        ],
      );
      final exp = explain(n);
      checkInvariants(n, exp);

      final kclSteps = exp.steps.where((s) => s.kind == StepKind.kcl).toList();
      expect(kclSteps.length, 1);
      expect(kclSteps.single.nodes, equals(const ['3']));
    });

    test('swapped inp and inn builds explanation with same node voltages', () {
      final normal = explain(_inverting());
      final swappedNetlist = _inverting(swapInputs: true);
      final swapped = explain(swappedNetlist);
      checkInvariants(swappedNetlist, swapped);

      for (final node in normal.solution.nodeVoltages.keys) {
        expect(
          swapped.solution.nodeVoltages[node],
          closeTo(normal.solution.nodeVoltages[node]!, _tol),
        );
      }
    });

    test('voltage source V2(4,3) tied to op-amp output', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 1.0),
          Element(
            id: 'R1',
            type: ElementType.r,
            nodes: ['1', '2'],
            value: 1000.0,
          ),
          Element(
            id: 'RF',
            type: ElementType.r,
            nodes: ['2', '4'],
            value: 10000.0,
          ),
          Element(id: 'V2', type: ElementType.v, nodes: ['4', '3'], value: 2.0),
          Element(
            id: 'RL',
            type: ElementType.r,
            nodes: ['4', '0'],
            value: 2000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['0', '2', '3'],
            value: 0.0,
          ),
        ],
      );
      final exp = explain(n);
      checkInvariants(n, exp);

      expect(exp.solution.nodeVoltages['4'], closeTo(-10.0, _tol));
      expect(exp.solution.nodeVoltages['3'], closeTo(-12.0, _tol));
      expect(exp.solution.elementCurrents['U1'], closeTo(-0.006, _tol));
      expect(exp.solution.elementPowers['U1'], closeTo(-0.072, _tol));

      expect(exp.steps.where((s) => s.kind == StepKind.supernode), isEmpty);
      final kclSteps = exp.steps.where((s) => s.kind == StepKind.kcl).toList();
      expect(kclSteps.length, 1);
      expect(kclSteps.single.nodes, equals(const ['2']));

      final v2Constraints = exp.steps
          .where(
            (s) => s.kind == StepKind.constraint && s.elements.contains('V2'),
          )
          .toList();
      expect(v2Constraints.length, 1);

      final outStep =
          exp.steps.singleWhere((s) => s.kind == StepKind.opampOutput);
      expect(
        outStep.equations.single.right,
        equals(const [UnknownCurrent(-1.0, 'V2')]),
      );
      expect(
        evalTerms(outStep.equations.single.right, exp.solution),
        closeTo(-0.006, _tol),
      );
    });

    test('Thevenin openCircuit/testSource explain succeeds, shortCircuit fails',
        () {
      final res = thevenin(
        _inverting(),
        plus: '3',
        minus: '0',
        exclude: const {'RL'},
      );

      final openExp = explain(res.openCircuit);
      checkInvariants(res.openCircuit, openExp);
      expect(openExp.solution.nodeVoltages['3'], closeTo(-10.0, _tol));

      final testExp = explain(res.testSource);
      checkInvariants(res.testSource, testExp);
      expect(testExp.solution.nodeVoltages['3'], closeTo(0.0, _tol));

      expect(
        () => explain(res.shortCircuit),
        throwsA(isA<VoltageSourceLoop>()),
      );
    });

    test('CCCS controlled by I(U1) throws ExplainNotSupported, solve succeeds',
        () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 1.0),
          Element(
            id: 'R1',
            type: ElementType.r,
            nodes: ['1', '2'],
            value: 1000.0,
          ),
          Element(
            id: 'RF',
            type: ElementType.r,
            nodes: ['2', '3'],
            value: 1000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['0', '2', '3'],
            value: 0.0,
          ),
          Element(
            id: 'F1',
            type: ElementType.cccs,
            nodes: ['4', '0'],
            value: 2.0,
            control: Control.current('U1'),
          ),
          Element(
            id: 'R2',
            type: ElementType.r,
            nodes: ['4', '0'],
            value: 1000.0,
          ),
        ],
      );

      final sol = solve(n);
      expect(sol.nodeVoltages['3'], closeTo(-1.0, _tol));
      expect(
        () => explain(n),
        throwsA(
          isA<ExplainNotSupported>().having(
            (e) => e.involvedIds,
            'involvedIds',
            equals(const ['U1']),
          ),
        ),
      );
    });

    test('chained CCCS/CCVS controlling op-amp current throws ExplainNotSupported',
        () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 1.0),
          Element(
            id: 'R1',
            type: ElementType.r,
            nodes: ['1', '2'],
            value: 1000.0,
          ),
          Element(
            id: 'RF',
            type: ElementType.r,
            nodes: ['2', '3'],
            value: 1000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['0', '2', '3'],
            value: 0.0,
          ),
          Element(
            id: 'F1',
            type: ElementType.cccs,
            nodes: ['4', '0'],
            value: 1.0,
            control: Control.current('U1'),
          ),
          Element(
            id: 'R2',
            type: ElementType.r,
            nodes: ['4', '0'],
            value: 1000.0,
          ),
          Element(
            id: 'H1',
            type: ElementType.ccvs,
            nodes: ['5', '0'],
            value: 10.0,
            control: Control.current('F1'),
          ),
          Element(
            id: 'R3',
            type: ElementType.r,
            nodes: ['5', '0'],
            value: 1000.0,
          ),
        ],
      );

      expect(
        () => explain(n),
        throwsA(
          isA<ExplainNotSupported>().having(
            (e) => e.involvedIds,
            'involvedIds',
            equals(const ['U1']),
          ),
        ),
      );
    });

    test('unsolvable circuit with CCCS referencing op-amp throws solver error',
        () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 1.0),
          Element(
            id: 'RL',
            type: ElementType.r,
            nodes: ['2', '0'],
            value: 1000.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['1', '0', '2'],
            value: 0.0,
          ),
          Element(
            id: 'F1',
            type: ElementType.cccs,
            nodes: ['3', '0'],
            value: 1.0,
            control: Control.current('U1'),
          ),
          Element(
            id: 'R2',
            type: ElementType.r,
            nodes: ['3', '0'],
            value: 1000.0,
          ),
        ],
      );

      expect(() => explain(n), throwsA(isA<SingularCircuit>()));
    });

    test('opampOutput skips self-loop elements on out node', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: ['1', '0'], value: 5.0),
          Element(
            id: 'RL',
            type: ElementType.r,
            nodes: ['2', '0'],
            value: 1000.0,
          ),
          Element(
            id: 'RS',
            type: ElementType.r,
            nodes: ['2', '2'],
            value: 500.0,
          ),
          Element(
            id: 'U1',
            type: ElementType.opamp,
            nodes: ['1', '2', '2'],
            value: 0.0,
          ),
        ],
      );

      final exp = explain(n);
      checkInvariants(n, exp);
      final outStep =
          exp.steps.singleWhere((s) => s.kind == StepKind.opampOutput);
      expect(
        outStep.equations.single.right,
        equals(const [
          ResistorCurrent(coef: 1.0, from: '2', to: '0', elementId: 'RL'),
        ]),
      );
    });
  });
}
