import 'package:circuit_core/circuit_core.dart';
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

void main() {
  group('SPEC_v2 thevenin acceptance table', () {
    test('#1 divider with excluded load RL', () {
      final netlist = Netlist(
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '0', 10),
          _el('R1', ElementType.r, '1', '2', 2000),
          _el('R2', ElementType.r, '2', '0', 3000),
          _el('RL', ElementType.r, '2', '0', 1000),
        ],
      );

      final res = thevenin(netlist, plus: '2', minus: '0', exclude: {'RL'});
      expect(res.vth, closeTo(6.0, tol));
      expect(res.isc, closeTo(0.005, tol));
      expect(res.rth, closeTo(1200.0, tol));

      // All three auxiliary netlists can be passed to explain().
      expect(explain(res.openCircuit).steps, isNotEmpty);
      expect(explain(res.shortCircuit).steps, isNotEmpty);
      expect(explain(res.testSource).steps, isNotEmpty);
    });

    test('#2 current source and parallel resistor', () {
      final netlist = Netlist(
        ground: '0',
        elements: [
          _el('I1', ElementType.i, '0', '1', 2),
          _el('R1', ElementType.r, '1', '0', 5),
        ],
      );

      final res = thevenin(netlist, plus: '1', minus: '0');
      expect(res.vth, closeTo(10.0, tol));
      expect(res.isc, closeTo(2.0, tol));
      expect(res.rth, closeTo(5.0, tol));
    });

    test('#3 ideal current source with excluded load', () {
      final netlist = Netlist(
        ground: '0',
        elements: [
          _el('I1', ElementType.i, '0', '1', 2),
          _el('RL', ElementType.r, '1', '0', 7),
        ],
      );

      final res = thevenin(netlist, plus: '1', minus: '0', exclude: {'RL'});
      expect(res.vth, isNull);
      expect(res.isc, closeTo(2.0, tol));
      expect(res.rth, isNull);
    });

    test('#4 ideal voltage source with excluded load', () {
      final netlist = Netlist(
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '0', 10),
          _el('RL', ElementType.r, '1', '0', 7),
        ],
      );

      final res = thevenin(netlist, plus: '1', minus: '0', exclude: {'RL'});
      expect(res.vth, closeTo(10.0, tol));
      expect(res.isc, isNull);
      expect(res.rth, closeTo(0.0, tol));
    });

    test('#5 dependent VCCS giving negative Thevenin resistance', () {
      final netlist = Netlist(
        ground: '0',
        elements: [
          _el('R1', ElementType.r, '1', '0', 10),
          _el(
            'G1',
            ElementType.vccs,
            '0',
            '1',
            0.2,
            control: Control.voltage(['1', '0']),
          ),
        ],
      );

      final res = thevenin(netlist, plus: '1', minus: '0');
      expect(res.vth, closeTo(0.0, tol));
      expect(res.isc, closeTo(0.0, tol));
      expect(res.rth, closeTo(-10.0, tol));
    });
  });

  group('thevenin error cases', () {
    test('throws NoEquivalent when both vth and isc are null', () {
      // Parallel voltage sources cause VoltageSourceLoop in both openCircuit
      // and shortCircuit, so both vth and isc are null.
      final netlist = Netlist(
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '0', 5),
          _el('V2', ElementType.v, '1', '0', 10),
        ],
      );

      expect(
        () => thevenin(netlist, plus: '1', minus: '0'),
        throwsA(isA<NoEquivalent>()),
      );
    });

    test('throws FormatException when port node has no remaining elements', () {
      final netlist = Netlist(
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '0', 10),
          _el('R1', ElementType.r, '1', '2', 100),
          _el('RL', ElementType.r, '2', '0', 200),
        ],
      );

      expect(
        () => thevenin(netlist, plus: '2', minus: '0', exclude: {'R1', 'RL'}),
        throwsA(isA<FormatException>()),
      );
    });

    test('throws FormatException when control references an excluded element',
        () {
      final netlist = Netlist(
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '0', 10),
          _el('R1', ElementType.r, '1', '0', 5),
          _el(
            'F1',
            ElementType.cccs,
            '0',
            '2',
            2,
            control: Control.current('R1'),
          ),
          _el('R2', ElementType.r, '2', '0', 4),
        ],
      );

      expect(
        () => thevenin(netlist, plus: '2', minus: '0', exclude: {'R1'}),
        throwsA(isA<FormatException>()),
      );
    });

    test('propagates NoGround from solve', () {
      final netlist = Netlist(
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '2', 10),
          _el('R1', ElementType.r, '1', '2', 100),
        ],
      );

      expect(
        () => thevenin(netlist, plus: '1', minus: '2'),
        throwsA(isA<NoGround>()),
      );
    });
  });

  group('answer() for all 5 query kinds', () {
    test('returns answers in query order and ignores queries in solve()', () {
      final netlist = Netlist(
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '0', 10),
          _el('R1', ElementType.r, '1', '2', 2000),
          _el('R2', ElementType.r, '2', '0', 3000),
          _el('RL', ElementType.r, '2', '0', 1000),
        ],
        queries: [
          NetlistVoltageQuery(['2', '0']),
          NetlistCurrentQuery('R1'),
          NetlistPowerQuery('RL'),
          NetlistTheveninQuery(['2', '0'], exclude: const ['RL']),
          NetlistNortonQuery(['2', '0'], exclude: const ['RL']),
        ],
      );

      // solve() still solves the full circuit including RL:
      // R2 || RL = 750 Ω, v2 = 10 * 750 / 2750 = 30/11 V
      final sol = solve(netlist);
      final expectedV2 = 30.0 / 11.0;
      final expectedIR1 = (10.0 - expectedV2) / 2000.0;
      final expectedPRL = expectedV2 * expectedV2 / 1000.0;
      expect(sol.nodeVoltages['2'], closeTo(expectedV2, tol));

      final answers = answer(netlist);
      expect(answers.length, 5);

      final vAns = answers[0] as VoltageAnswer;
      expect(vAns.between, equals(['2', '0']));
      expect(vAns.voltage, closeTo(expectedV2, tol));

      final iAns = answers[1] as CurrentAnswer;
      expect(iAns.element, 'R1');
      expect(iAns.current, closeTo(expectedIR1, tol));

      final pAns = answers[2] as PowerAnswer;
      expect(pAns.element, 'RL');
      expect(pAns.power, closeTo(expectedPRL, tol));

      final thAns = answers[3] as TheveninAnswer;
      expect(thAns.port, equals(['2', '0']));
      expect(thAns.exclude, equals(['RL']));
      expect(thAns.vth, closeTo(6.0, tol));
      expect(thAns.isc, closeTo(0.005, tol));
      expect(thAns.rth, closeTo(1200.0, tol));

      final nrAns = answers[4] as NortonAnswer;
      expect(nrAns.port, equals(['2', '0']));
      expect(nrAns.exclude, equals(['RL']));
      expect(nrAns.isc, closeTo(0.005, tol));
      expect(nrAns.rth, closeTo(1200.0, tol));
    });
  });

  group('explain() query filtering on results step', () {
    test('lists only queried nodes and elements when value queries exist', () {
      final baseElements = [
        _el('V1', ElementType.v, '1', '0', 10),
        _el('R1', ElementType.r, '1', '2', 2000),
        _el('R2', ElementType.r, '2', '0', 3000),
      ];

      final fullExp = explain(
        Netlist(
          ground: '0',
          elements: baseElements,
          queries: [
            NetlistTheveninQuery(['2', '0']),
          ],
        ),
      );
      final fullResults =
          fullExp.steps.singleWhere((s) => s.kind == StepKind.results);
      expect(fullResults.nodes, equals(['0', '1', '2']));
      expect(fullResults.elements, equals(['V1', 'R1', 'R2']));

      final filteredExp = explain(
        Netlist(
          ground: '0',
          elements: baseElements,
          queries: [
            NetlistVoltageQuery(['2', '0']),
            NetlistPowerQuery('R2'),
          ],
        ),
      );
      final filteredResults =
          filteredExp.steps.singleWhere((s) => s.kind == StepKind.results);
      expect(filteredResults.nodes, equals(['0', '2']));
      expect(filteredResults.elements, equals(['R2']));

      // All non-results steps (equations) remain identical.
      final fullNonResults =
          fullExp.steps.where((s) => s.kind != StepKind.results).toList();
      final filteredNonResults =
          filteredExp.steps.where((s) => s.kind != StepKind.results).toList();
      expect(filteredNonResults, equals(fullNonResults));
    });
  });
}
