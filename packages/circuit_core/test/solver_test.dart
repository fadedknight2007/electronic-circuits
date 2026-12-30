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

void _assertPhysicalLaws(Netlist netlist, Solution solution) {
  expect(solution.nodeVoltages.containsKey(netlist.ground), isTrue);
  expect(solution.nodeVoltages[netlist.ground], 0.0);

  final allNodes = <String>{netlist.ground};
  for (final element in netlist.elements) {
    allNodes
      ..add(element.nodes[0])
      ..add(element.nodes[1]);
  }
  expect(solution.nodeVoltages.keys.toSet(), equals(allNodes));
  expect(
    solution.elementCurrents.keys.toSet(),
    equals(netlist.elements.map((e) => e.id).toSet()),
  );
  expect(
    solution.elementPowers.keys.toSet(),
    equals(netlist.elements.map((e) => e.id).toSet()),
  );

  // Sum of absorbed powers across all elements must be 0.
  final totalPower = solution.elementPowers.values.fold<double>(
    0.0,
    (sum, p) => sum + p,
  );
  expect(totalPower, closeTo(0.0, tol));

  // KCL residual (sum of currents leaving node) must be 0 at every node.
  final kcl = <String, double>{for (final node in allNodes) node: 0.0};
  for (final element in netlist.elements) {
    final current = solution.elementCurrents[element.id]!;
    kcl[element.nodes[0]] = kcl[element.nodes[0]]! + current;
    kcl[element.nodes[1]] = kcl[element.nodes[1]]! - current;
  }
  for (final entry in kcl.entries) {
    expect(
      entry.value,
      closeTo(0.0, tol),
      reason: 'KCL residual at node "${entry.key}"',
    );
  }
}

void main() {
  group('DC solver acceptance tests', () {
    test('#1 voltage divider', () {
      final netlist = Netlist(
        version: 2,
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '0', 10),
          _el('R1', ElementType.r, '1', '2', 2000),
          _el('R2', ElementType.r, '2', '0', 3000),
        ],
      );

      final sol = solve(netlist);
      expect(sol.nodeVoltages['2'], closeTo(6.0, tol));
      expect(sol.elementCurrents['R1'], closeTo(0.002, tol));
      expect(sol.elementCurrents['V1'], closeTo(-0.002, tol));
      _assertPhysicalLaws(netlist, sol);
    });

    test('#2 current source and resistor', () {
      final netlist = Netlist(
        version: 2,
        ground: '0',
        elements: [
          _el('I1', ElementType.i, '0', '1', 2),
          _el('R1', ElementType.r, '1', '0', 5),
        ],
      );

      final sol = solve(netlist);
      expect(sol.nodeVoltages['1'], closeTo(10.0, tol));
      _assertPhysicalLaws(netlist, sol);
    });

    test('#3 divider driving VCVS', () {
      final netlist = Netlist(
        version: 2,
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
      );

      final sol = solve(netlist);
      expect(sol.nodeVoltages['2'], closeTo(5.0, tol));
      expect(sol.nodeVoltages['3'], closeTo(10.0, tol));
      _assertPhysicalLaws(netlist, sol);
    });

    test('#4 CCCS driven by resistor current', () {
      final netlist = Netlist(
        version: 2,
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
      );

      final sol = solve(netlist);
      expect(sol.nodeVoltages['2'], closeTo(24.0, tol));
      _assertPhysicalLaws(netlist, sol);
    });

    test('#5 floating voltage source with current source', () {
      final netlist = Netlist(
        version: 2,
        ground: '0',
        elements: [
          _el('I1', ElementType.i, '0', '1', 2),
          _el('V1', ElementType.v, '1', '2', 6),
          _el('R1', ElementType.r, '1', '0', 2),
          _el('R2', ElementType.r, '2', '0', 4),
        ],
      );

      final sol = solve(netlist);
      expect(sol.nodeVoltages['1'], closeTo(14.0 / 3.0, tol));
      expect(sol.nodeVoltages['2'], closeTo(-4.0 / 3.0, tol));
      _assertPhysicalLaws(netlist, sol);
    });

    test('#6 CCVS driving VCCS', () {
      final netlist = Netlist(
        version: 2,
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
      );

      final sol = solve(netlist);
      expect(sol.nodeVoltages['2'], closeTo(6.0, tol));
      expect(sol.nodeVoltages['3'], closeTo(6.0, tol));
      _assertPhysicalLaws(netlist, sol);
    });

    test('supports non-"0" ground node name', () {
      final netlist = Netlist(
        version: 2,
        ground: 'GND',
        elements: [
          _el('V1', ElementType.v, 'in', 'GND', 12),
          _el('R1', ElementType.r, 'in', 'out', 100),
          _el('R2', ElementType.r, 'out', 'GND', 200),
        ],
      );

      final sol = solve(netlist);
      expect(sol.nodeVoltages['GND'], 0.0);
      expect(sol.nodeVoltages['in'], closeTo(12.0, tol));
      expect(sol.nodeVoltages['out'], closeTo(8.0, tol));
      _assertPhysicalLaws(netlist, sol);
    });
  });

  group('DC solver errors', () {
    test('throws NoGround when no element touches ground', () {
      final netlist = Netlist(
        version: 2,
        ground: 'GND',
        elements: [
          _el('V1', ElementType.v, 'a', 'b', 5),
          _el('R1', ElementType.r, 'a', 'b', 10),
        ],
      );

      expect(
        () => solve(netlist),
        throwsA(
          isA<NoGround>()
              .having((e) => e, 'is CircuitError', isA<CircuitError>())
              .having((e) => e.involvedIds, 'involvedIds', contains('GND')),
        ),
      );
    });

    test('throws FloatingNode for disconnected component', () {
      final netlist = Netlist(
        version: 2,
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '0', 5),
          _el('R1', ElementType.r, '1', '0', 10),
          _el('R2', ElementType.r, 'a', 'b', 100),
        ],
      );

      expect(
        () => solve(netlist),
        throwsA(
          isA<FloatingNode>().having(
            (e) => e.involvedIds,
            'involvedIds',
            containsAll(['a', 'b']),
          ),
        ),
      );
    });

    test('throws VoltageSourceLoop for loop of V, VCVS, CCVS', () {
      final netlist = Netlist(
        version: 2,
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '0', 10),
          _el('R1', ElementType.r, '1', '0', 5),
          _el(
            'E1',
            ElementType.vcvs,
            '2',
            '1',
            1,
            control: Control.voltage(['1', '0']),
          ),
          _el(
            'H1',
            ElementType.ccvs,
            '2',
            '0',
            2,
            control: Control.current('R1'),
          ),
        ],
      );

      expect(
        () => solve(netlist),
        throwsA(
          isA<VoltageSourceLoop>().having(
            (e) => e.involvedIds,
            'involvedIds',
            unorderedEquals(['V1', 'E1', 'H1']),
          ),
        ),
      );
    });

    test(
        'throws CurrentSourceCutset when removing current sources isolates a node',
        () {
      final netlist = Netlist(
        version: 2,
        ground: '0',
        elements: [
          _el('I1', ElementType.i, '0', '1', 2),
          _el('R1', ElementType.r, '1', '2', 10),
        ],
      );

      expect(
        () => solve(netlist),
        throwsA(
          isA<CurrentSourceCutset>().having(
            (e) => e.involvedIds,
            'involvedIds',
            containsAll(['1', '2', 'I1']),
          ),
        ),
      );
    });

    test('throws SingularCircuit when relative pivot falls below 1e-12', () {
      final netlist = Netlist(
        version: 2,
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '0', 10),
          _el('R1', ElementType.r, '1', '0', 10),
          _el(
            'E1',
            ElementType.vcvs,
            '2',
            '0',
            1,
            control: Control.voltage(['2', '0']),
          ),
        ],
      );

      expect(
        () => solve(netlist),
        throwsA(
          isA<SingularCircuit>().having(
            (e) => e.involvedIds,
            'involvedIds',
            containsAll(['2', 'E1']),
          ),
        ),
      );
    });

    test('checks validation errors in the specified order', () {
      // NoGround precedes FloatingNode and VoltageSourceLoop.
      final noGroundAndLoop = Netlist(
        version: 2,
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '2', 5),
          _el('V2', ElementType.v, '2', '1', 5),
        ],
      );
      expect(() => solve(noGroundAndLoop), throwsA(isA<NoGround>()));

      // FloatingNode precedes VoltageSourceLoop and CurrentSourceCutset.
      final floatingAndLoop = Netlist(
        version: 2,
        ground: '0',
        elements: [
          _el('I1', ElementType.i, '0', '1', 1),
          _el('V1', ElementType.v, 'a', 'b', 5),
          _el('V2', ElementType.v, 'b', 'a', 5),
        ],
      );
      expect(() => solve(floatingAndLoop), throwsA(isA<FloatingNode>()));

      // VoltageSourceLoop precedes CurrentSourceCutset.
      final loopAndCutset = Netlist(
        version: 2,
        ground: '0',
        elements: [
          _el('V1', ElementType.v, '1', '0', 5),
          _el('V2', ElementType.v, '1', '0', 5),
          _el('I1', ElementType.i, '1', '2', 1),
        ],
      );
      expect(
        () => solve(loopAndCutset),
        throwsA(isA<VoltageSourceLoop>()),
      );
    });
  });
}
