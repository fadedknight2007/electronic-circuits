import 'package:circuit_core/circuit_core.dart';
import 'package:test/test.dart';

const double tol = 1e-9;

GridPoint _pt(int x, int y) => GridPoint(x, y);

SchematicPart _part(
  String id,
  PartType type,
  List<GridPoint> pins, {
  double? value,
  SchematicControl? control,
}) =>
    SchematicPart(
      id: id,
      type: type,
      pins: pins,
      value: value,
      control: control,
    );

void main() {
  group('Schematic to Netlist acceptance tests', () {
    test('#1 voltage divider with T-junction GND solves to v2 = 6', () {
      final schematic = Schematic(
        version: 2,
        parts: [
          _part('V1', PartType.v, [_pt(0, 0), _pt(0, 4)], value: 10),
          _part('R1', PartType.r, [_pt(0, 0), _pt(4, 0)], value: 2000),
          _part('R2', PartType.r, [_pt(4, 0), _pt(4, 4)], value: 3000),
          _part('GND1', PartType.gnd, [_pt(2, 4)]),
        ],
        wires: [
          [_pt(0, 4), _pt(4, 4)],
        ],
      );

      final result = toNetlist(schematic);
      final netlist = result.netlist;
      expect(netlist.ground, '0');
      expect(netlist.elements.length, 3);
      expect(netlist.elements[0].nodes, equals(['1', '0']));
      expect(netlist.elements[1].nodes, equals(['1', '2']));
      expect(netlist.elements[2].nodes, equals(['2', '0']));
      expect(result.nodeOfPoint[_pt(0, 0)], '1');
      expect(result.nodeOfPoint[_pt(4, 0)], '2');
      expect(result.nodeOfPoint[_pt(0, 4)], '0');
      expect(result.nodeOfPoint[_pt(2, 4)], '0');
      expect(result.nodeOfPoint[_pt(4, 4)], '0');

      final sol = solve(netlist);
      expect(sol.nodeVoltages['2'], closeTo(6.0, tol));
    });

    test('#2 crossing wires without shared vertex remain two separate nets',
        () {
      final schematic = Schematic(
        version: 2,
        parts: [
          _part('R1', PartType.r, [_pt(0, 2), _pt(2, 0)], value: 100),
          _part('R2', PartType.r, [_pt(4, 2), _pt(2, 4)], value: 200),
        ],
        wires: [
          [_pt(0, 2), _pt(4, 2)],
          [_pt(2, 0), _pt(2, 4)],
        ],
      );

      final result = toNetlist(schematic);
      final horizontalNode = result.nodeOfPoint[_pt(0, 2)]!;
      final verticalNode = result.nodeOfPoint[_pt(2, 0)]!;
      expect(horizontalNode, isNot(equals(verticalNode)));
      expect(result.nodeOfPoint[_pt(4, 2)], horizontalNode);
      expect(result.nodeOfPoint[_pt(2, 4)], verticalNode);
      expect(result.nodeOfPoint.containsKey(_pt(2, 2)), isFalse);
    });

    test('#3 crossing wires with vertex [2,2] on one wire form one net', () {
      final schematic = Schematic(
        version: 2,
        parts: [
          _part('R1', PartType.r, [_pt(0, 2), _pt(2, 0)], value: 100),
          _part('R2', PartType.r, [_pt(4, 2), _pt(2, 4)], value: 200),
        ],
        wires: [
          [_pt(0, 2), _pt(2, 2), _pt(4, 2)],
          [_pt(2, 0), _pt(2, 4)],
        ],
      );

      final result = toNetlist(schematic);
      final node = result.nodeOfPoint[_pt(0, 2)]!;
      expect(result.nodeOfPoint[_pt(4, 2)], node);
      expect(result.nodeOfPoint[_pt(2, 0)], node);
      expect(result.nodeOfPoint[_pt(2, 4)], node);
      expect(result.nodeOfPoint[_pt(2, 2)], node);
    });

    test('#4 two GND parts in different places both map to "0"', () {
      final schematic = Schematic(
        version: 2,
        parts: [
          _part('V1', PartType.v, [_pt(0, 0), _pt(0, 4)], value: 10),
          _part('R1', PartType.r, [_pt(0, 0), _pt(4, 0)], value: 2000),
          _part('R2', PartType.r, [_pt(4, 0), _pt(4, 4)], value: 3000),
          _part('GND1', PartType.gnd, [_pt(0, 4)]),
          _part('GND2', PartType.gnd, [_pt(4, 4)]),
        ],
        wires: const [],
      );

      final result = toNetlist(schematic);
      expect(result.nodeOfPoint[_pt(0, 4)], '0');
      expect(result.nodeOfPoint[_pt(4, 4)], '0');
      expect(result.netlist.elements[0].nodes, equals(['1', '0']));
      expect(result.netlist.elements[2].nodes, equals(['2', '0']));
      expect(solve(result.netlist).nodeVoltages['2'], closeTo(6.0, tol));
    });

    test('#5 VCVS pin-ref control resolves node names; v1 empty point fails',
        () {
      final valid = Schematic(
        version: 2,
        parts: [
          _part('V1', PartType.v, [_pt(0, 0), _pt(0, 4)], value: 10),
          _part('R1', PartType.r, [_pt(0, 0), _pt(4, 0)], value: 1000),
          _part('R2', PartType.r, [_pt(4, 0), _pt(4, 4)], value: 1000),
          _part(
            'E1',
            PartType.vcvs,
            [_pt(8, 0), _pt(8, 4)],
            value: 2,
            control: SchematicControl.voltage([
              PinRef(part: 'R2', pin: 'a'),
              PinRef(part: 'R2', pin: 'b'),
            ]),
          ),
          _part('R3', PartType.r, [_pt(8, 0), _pt(8, 4)], value: 1000),
          _part('GND1', PartType.gnd, [_pt(0, 4)]),
        ],
        wires: [
          [_pt(0, 4), _pt(4, 4), _pt(8, 4)],
        ],
      );

      final result = toNetlist(valid);
      final e1 = result.netlist.elements.firstWhere((e) => e.id == 'E1');
      expect(e1.control, equals(Control.voltage(['2', '0'])));
      expect(solve(result.netlist).nodeVoltages['3'], closeTo(10.0, tol));

      expect(
        () => Schematic.fromJson({
          'version': 1,
          'parts': [
            {
              'id': 'V1',
              'type': 'V',
              'pins': [
                [0, 0],
                [0, 4],
              ],
              'value': 10,
            },
            {
              'id': 'E1',
              'type': 'VCVS',
              'pins': [
                [8, 0],
                [8, 4],
              ],
              'value': 2,
              'control': {
                'voltage': [
                  [99, 99],
                  [0, 4],
                ],
              },
            },
            {
              'id': 'GND1',
              'type': 'GND',
              'pins': [
                [0, 4],
              ],
            },
          ],
          'wires': <Object?>[],
        }),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('control.voltage'),
          ),
        ),
      );
    });

    test('#6 no GND succeeds in conversion and solve throws NoGround', () {
      final schematic = Schematic(
        version: 2,
        parts: [
          _part('V1', PartType.v, [_pt(0, 0), _pt(0, 4)], value: 10),
          _part('R1', PartType.r, [_pt(0, 0), _pt(4, 0)], value: 100),
          _part('R2', PartType.r, [_pt(4, 0), _pt(0, 4)], value: 100),
        ],
        wires: const [],
      );

      final result = toNetlist(schematic);
      expect(result.netlist.ground, '0');
      expect(result.netlist.elements[0].nodes, equals(['1', '2']));
      expect(() => solve(result.netlist), throwsA(isA<NoGround>()));
    });

    test('#7 diagonal wire segment throws FormatException', () {
      final schematic = Schematic(
        version: 2,
        parts: [
          _part('R1', PartType.r, [_pt(0, 0), _pt(4, 4)], value: 100),
          _part('GND1', PartType.gnd, [_pt(4, 4)]),
        ],
        wires: [
          [_pt(0, 0), _pt(4, 4)],
        ],
      );

      expect(
        () => toNetlist(schematic),
        throwsA(isA<FormatException>()),
      );
    });

    test('#8 reordering wires does not change node names', () {
      final parts = [
        _part('V1', PartType.v, [_pt(0, 0), _pt(0, 6)], value: 10),
        _part('R1', PartType.r, [_pt(2, 0), _pt(6, 0)], value: 100),
        _part('R2', PartType.r, [_pt(6, 0), _pt(6, 6)], value: 200),
        _part('GND1', PartType.gnd, [_pt(3, 6)]),
      ];
      final wireA = [_pt(0, 0), _pt(2, 0)];
      final wireB = [_pt(0, 6), _pt(6, 6)];
      final wireC = [_pt(6, 6), _pt(6, 8)];

      final first = toNetlist(
        Schematic(version: 2, parts: parts, wires: [wireA, wireB, wireC]),
      );
      final second = toNetlist(
        Schematic(version: 2, parts: parts, wires: [wireC, wireA, wireB]),
      );

      expect(second.netlist, equals(first.netlist));
      expect(second.nodeOfPoint, equals(first.nodeOfPoint));
    });
  });

  group('Ticket 2.1 migrated v1 mid-segment control points', () {
    test('mid-segment control point migrates to pin ref and solves identically',
        () {
      final schematic = Schematic.fromJson({
        'version': 1,
        'parts': [
          {
            'id': 'V1',
            'type': 'V',
            'pins': [
              [0, 0],
              [0, 4],
            ],
            'value': 10,
          },
          {
            'id': 'R1',
            'type': 'R',
            'pins': [
              [0, 0],
              [4, 0],
            ],
            'value': 1000,
          },
          {
            'id': 'R2',
            'type': 'R',
            'pins': [
              [4, 0],
              [4, 4],
            ],
            'value': 1000,
          },
          {
            'id': 'E1',
            'type': 'VCVS',
            'pins': [
              [10, 0],
              [10, 4],
            ],
            'value': 2,
            'control': {
              'voltage': [
                [6, 0],
                [2, 4],
              ],
            },
          },
          {
            'id': 'GND1',
            'type': 'GND',
            'pins': [
              [0, 4],
            ],
          },
        ],
        'wires': [
          [
            [4, 0],
            [8, 0],
          ],
          [
            [0, 4],
            [4, 4],
            [10, 4],
          ],
        ],
      });

      final e1Part = schematic.parts.firstWhere((p) => p.id == 'E1');
      expect(
        e1Part.control,
        equals(
          SchematicControl.voltage([
            PinRef(part: 'R1', pin: 'b'),
            PinRef(part: 'V1', pin: 'b'),
          ]),
        ),
      );

      final result = toNetlist(schematic);
      final netlist = result.netlist;
      expect(netlist.elements[0].nodes, equals(['1', '0']));
      expect(netlist.elements[1].nodes, equals(['1', '2']));
      expect(netlist.elements[2].nodes, equals(['2', '0']));
      expect(netlist.elements[3].nodes, equals(['3', '0']));
      expect(
        netlist.elements[3].control,
        equals(Control.voltage(['2', '0'])),
      );

      final sol = solve(netlist);
      expect(sol.nodeVoltages['2'], closeTo(5.0, tol));
      expect(sol.nodeVoltages['3'], closeTo(10.0, tol));
    });

    test('control point at unconnected crossing fails without connecting wires',
        () {
      expect(
        () => Schematic.fromJson({
          'version': 1,
          'parts': [
            {
              'id': 'R1',
              'type': 'R',
              'pins': [
                [0, 2],
                [2, 0],
              ],
              'value': 100,
            },
            {
              'id': 'R2',
              'type': 'R',
              'pins': [
                [4, 2],
                [2, 4],
              ],
              'value': 200,
            },
            {
              'id': 'E1',
              'type': 'VCVS',
              'pins': [
                [8, 0],
                [8, 4],
              ],
              'value': 2,
              'control': {
                'voltage': [
                  [2, 2],
                  [0, 2],
                ],
              },
            },
            {
              'id': 'GND1',
              'type': 'GND',
              'pins': [
                [8, 4],
              ],
            },
          ],
          'wires': [
            [
              [0, 2],
              [4, 2],
            ],
            [
              [2, 0],
              [2, 4],
            ],
          ],
        }),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('control.voltage'),
          ),
        ),
      );

      // Without the offending control point, the crossing wires stay separate.
      final withoutControl = Schematic(
        version: 2,
        parts: [
          _part('R1', PartType.r, [_pt(0, 2), _pt(2, 0)], value: 100),
          _part('R2', PartType.r, [_pt(4, 2), _pt(2, 4)], value: 200),
        ],
        wires: [
          [_pt(0, 2), _pt(4, 2)],
          [_pt(2, 0), _pt(2, 4)],
        ],
      );
      final separate = toNetlist(withoutControl);
      expect(
        separate.nodeOfPoint[_pt(0, 2)],
        isNot(equals(separate.nodeOfPoint[_pt(2, 0)])),
      );
    });

    test('control point on unnamed net throws FormatException', () {
      expect(
        () => Schematic.fromJson({
          'version': 1,
          'parts': [
            {
              'id': 'V1',
              'type': 'V',
              'pins': [
                [0, 0],
                [0, 4],
              ],
              'value': 10,
            },
            {
              'id': 'E1',
              'type': 'VCVS',
              'pins': [
                [8, 0],
                [8, 4],
              ],
              'value': 2,
              'control': {
                'voltage': [
                  [20, 2],
                  [0, 4],
                ],
              },
            },
            {
              'id': 'GND1',
              'type': 'GND',
              'pins': [
                [0, 4],
              ],
            },
          ],
          'wires': [
            [
              [20, 0],
              [20, 4],
            ],
          ],
        }),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('control.voltage'),
          ),
        ),
      );
    });
  });
}
