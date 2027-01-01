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

    test('explain calls solve first then throws ExplainNotSupported', () {
      final valid = _inverting();
      expect(
        () => explain(valid),
        throwsA(
          isA<ExplainNotSupported>().having(
            (e) => e.involvedIds,
            'involvedIds',
            equals(const ['U1']),
          ),
        ),
      );

      final invalid = Netlist(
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
      expect(() => explain(invalid), throwsA(isA<VoltageSourceLoop>()));
    });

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
}
