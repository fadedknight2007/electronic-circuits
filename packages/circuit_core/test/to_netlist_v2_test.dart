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
  group('V2-B toNetlist acceptance tests', () {
    test('moving a referenced part preserves control and query resolution', () {
      Schematic buildAt({required int r2X}) => Schematic(
            version: 2,
            parts: [
              _part('V1', PartType.v, [_pt(0, 0), _pt(0, 4)], value: 10),
              _part('R1', PartType.r, [_pt(0, 0), _pt(4, 0)], value: 1000),
              _part('R2', PartType.r, [_pt(r2X, 0), _pt(r2X, 4)], value: 1000),
              _part(
                'E1',
                PartType.vcvs,
                [_pt(16, 0), _pt(16, 4)],
                value: 2,
                control: SchematicControl.voltage([
                  PinRef(part: 'R2', pin: 'a'),
                  PinRef(part: 'R2', pin: 'b'),
                ]),
              ),
              _part('R3', PartType.r, [_pt(16, 0), _pt(16, 4)], value: 1000),
              _part('G', PartType.gnd, [_pt(0, 4)]),
            ],
            wires: [
              [_pt(4, 0), _pt(r2X, 0)],
              [_pt(0, 4), _pt(r2X, 4), _pt(16, 4)],
            ],
            queries: [
              SchematicVoltageQuery([
                PinRef(part: 'R2', pin: 'a'),
                PinRef(part: 'G', pin: 'g'),
              ]),
              SchematicTheveninQuery(
                [PinRef(part: 'R2', pin: 'a'), PinRef(part: 'R2', pin: 'b')],
                exclude: const ['E1', 'R3'],
              ),
            ],
          );

      final before = toNetlist(buildAt(r2X: 4));
      final after = toNetlist(buildAt(r2X: 10));

      final e1Before = before.netlist.elements.firstWhere((e) => e.id == 'E1');
      final e1After = after.netlist.elements.firstWhere((e) => e.id == 'E1');
      expect(e1After.control, equals(e1Before.control));
      expect(e1After.control, equals(Control.voltage(['2', '0'])));

      expect(after.netlist.queries, equals(before.netlist.queries));
      expect(after.nodeOfPoint[_pt(10, 0)], '2');
      expect(after.nodeOfPoint[_pt(10, 4)], '0');

      final solBefore = solve(before.netlist);
      final solAfter = solve(after.netlist);
      expect(solAfter.nodeVoltages['2'], closeTo(5.0, tol));
      expect(solAfter.nodeVoltages['3'], closeTo(10.0, tol));
      expect(solAfter, equals(solBefore));
    });

    test('rotating a part by swapping pins preserves meaning of a and b', () {
      Schematic build({required bool rotated}) {
        final r2Pins =
            rotated ? [_pt(4, 4), _pt(4, 0)] : [_pt(4, 0), _pt(4, 4)];
        return Schematic(
          version: 2,
          parts: [
            _part('V1', PartType.v, [_pt(0, 0), _pt(0, 4)], value: 10),
            _part('R1', PartType.r, [_pt(0, 0), _pt(4, 0)], value: 1000),
            _part('R2', PartType.r, r2Pins, value: 1000),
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
            _part('G', PartType.gnd, [_pt(0, 4)]),
          ],
          wires: [
            [_pt(0, 4), _pt(4, 4), _pt(8, 4)],
          ],
          queries: [
            SchematicVoltageQuery([
              PinRef(part: 'R2', pin: 'a'),
              PinRef(part: 'R2', pin: 'b'),
            ]),
          ],
        );
      }

      final normal = toNetlist(build(rotated: false));
      final rotated = toNetlist(build(rotated: true));

      final e1Normal = normal.netlist.elements.firstWhere((e) => e.id == 'E1');
      final e1Rotated =
          rotated.netlist.elements.firstWhere((e) => e.id == 'E1');
      expect(e1Normal.control, equals(Control.voltage(['2', '0'])));
      expect(e1Rotated.control, equals(Control.voltage(['0', '2'])));

      expect(
        normal.netlist.queries.single,
        equals(NetlistVoltageQuery(['2', '0'])),
      );
      expect(
        rotated.netlist.queries.single,
        equals(NetlistVoltageQuery(['0', '2'])),
      );

      final solNormal = solve(normal.netlist);
      final solRotated = solve(rotated.netlist);
      expect(solNormal.nodeVoltages['3'], closeTo(10.0, tol));
      expect(solRotated.nodeVoltages['3'], closeTo(-10.0, tol));
    });

    test('reports all parts with null values in MissingValue', () {
      final schematic = Schematic(
        version: 2,
        parts: [
          _part('V1', PartType.v, [_pt(0, 0), _pt(0, 4)], value: null),
          _part('R1', PartType.r, [_pt(0, 0), _pt(4, 0)], value: 1000),
          _part('R2', PartType.r, [_pt(4, 0), _pt(4, 4)], value: null),
          _part('I1', PartType.i, [_pt(0, 4), _pt(4, 0)], value: null),
          _part('G', PartType.gnd, [_pt(0, 4)]),
        ],
        wires: const [],
      );

      expect(
        () => toNetlist(schematic),
        throwsA(
          isA<MissingValue>()
              .having((e) => e, 'is CircuitError', isA<CircuitError>())
              .having(
                (e) => e.involvedIds,
                'involvedIds',
                equals(['V1', 'R2', 'I1']),
              )
              .having(
                (e) => e.message,
                'message',
                allOf(contains('V1'), contains('R2'), contains('I1')),
              ),
        ),
      );
    });

    test('resolves all 5 query kinds from Schematic to Netlist and keeps nodeOfPoint',
        () {
      final schematic = Schematic(
        version: 2,
        parts: [
          _part('V1', PartType.v, [_pt(0, 0), _pt(0, 4)], value: 10),
          _part('R1', PartType.r, [_pt(0, 0), _pt(4, 0)], value: 2000),
          _part('R2', PartType.r, [_pt(4, 0), _pt(4, 4)], value: 3000),
          _part('RL', PartType.r, [_pt(8, 0), _pt(8, 4)], value: 1000),
          _part('G', PartType.gnd, [_pt(0, 4)]),
        ],
        wires: [
          [_pt(4, 0), _pt(8, 0)],
          [_pt(0, 4), _pt(4, 4), _pt(8, 4)],
        ],
        queries: [
          SchematicVoltageQuery([
            PinRef(part: 'R1', pin: 'b'),
            PinRef(part: 'G', pin: 'g'),
          ]),
          SchematicCurrentQuery('R1'),
          SchematicPowerQuery('RL'),
          SchematicTheveninQuery(
            [PinRef(part: 'RL', pin: 'a'), PinRef(part: 'G', pin: 'g')],
            exclude: const ['RL'],
          ),
          SchematicNortonQuery(
            [PinRef(part: 'R2', pin: 'a'), PinRef(part: 'R2', pin: 'b')],
          ),
        ],
      );

      final result = toNetlist(schematic);
      expect(result.nodeOfPoint[_pt(0, 0)], '1');
      expect(result.nodeOfPoint[_pt(4, 0)], '2');
      expect(result.nodeOfPoint[_pt(8, 0)], '2');
      expect(result.nodeOfPoint[_pt(0, 4)], '0');

      expect(
        result.netlist.queries,
        equals([
          NetlistVoltageQuery(['2', '0']),
          NetlistCurrentQuery('R1'),
          NetlistPowerQuery('RL'),
          NetlistTheveninQuery(['2', '0'], exclude: const ['RL']),
          NetlistNortonQuery(['2', '0']),
        ]),
      );
    });
  });
}
