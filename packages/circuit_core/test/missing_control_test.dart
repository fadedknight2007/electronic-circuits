import 'dart:convert';

import 'package:circuit_core/circuit_core.dart';
import 'package:test/test.dart';

GridPoint _pt(int x, int y) => GridPoint(x, y);

void main() {
  group('Schematic control: null / absent', () {
    test('JSON round-trips dependent sources with control: null and absent',
        () {
      final input = {
        'version': 2,
        'parts': [
          {
            'id': 'E1',
            'type': 'VCVS',
            'pins': [
              [0, 0],
              [0, 4],
            ],
            'value': 2,
            'control': null,
          },
          {
            'id': 'G1',
            'type': 'VCCS',
            'pins': [
              [4, 0],
              [4, 4],
            ],
            'value': 0.5,
          },
          {
            'id': 'H1',
            'type': 'CCVS',
            'pins': [
              [8, 0],
              [8, 4],
            ],
            'value': 10,
            'control': null,
          },
          {
            'id': 'F1',
            'type': 'CCCS',
            'pins': [
              [12, 0],
              [12, 4],
            ],
            'value': 3,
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
      };

      final schematic = Schematic.fromJson(input);
      for (final id in ['E1', 'G1', 'H1', 'F1']) {
        final part = schematic.parts.firstWhere((p) => p.id == id);
        expect(part.control, isNull);
        expect(part.toJson().containsKey('control'), isFalse);
      }

      final reencoded = jsonDecode(jsonEncode(schematic.toJson()));
      final restored = Schematic.fromJson(reencoded);
      expect(restored, equals(schematic));
      expect(restored.toJson(), equals(schematic.toJson()));
    });

    test('still rejects mismatched control kind on SchematicPart', () {
      expect(
        () => SchematicPart.fromJson({
          'id': 'E1',
          'type': 'VCVS',
          'pins': [
            [0, 0],
            [0, 4],
          ],
          'value': 2,
          'control': {'current': 'R1'},
        }),
        throwsA(isA<FormatException>()),
      );

      expect(
        () => SchematicPart.fromJson({
          'id': 'F1',
          'type': 'CCCS',
          'pins': [
            [0, 0],
            [0, 4],
          ],
          'value': 2,
          'control': {
            'voltage': [
              {'part': 'R1', 'pin': 'a'},
              {'part': 'R1', 'pin': 'b'},
            ],
          },
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('Netlist still requires control on all dependent source types', () {
      for (final type in ['VCVS', 'VCCS', 'CCVS', 'CCCS']) {
        expect(
          () => Element.fromJson({
            'id': 'D1',
            'type': type,
            'nodes': ['1', '0'],
            'value': 2,
          }),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('control'),
            ),
          ),
        );

        expect(
          () => Element.fromJson({
            'id': 'D1',
            'type': type,
            'nodes': ['1', '0'],
            'value': 2,
            'control': null,
          }),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('control'),
            ),
          ),
        );
      }
    });
  });

  group('MissingControl and Schematic helpers', () {
    test('toNetlist throws MissingControl listing all missing controls', () {
      final schematic = Schematic(
        version: 2,
        parts: [
          SchematicPart(
            id: 'V1',
            type: PartType.v,
            pins: [_pt(0, 0), _pt(0, 4)],
            value: 10,
          ),
          SchematicPart(
            id: 'E1',
            type: PartType.vcvs,
            pins: [_pt(4, 0), _pt(4, 4)],
            value: 2,
          ),
          SchematicPart(
            id: 'F1',
            type: PartType.cccs,
            pins: [_pt(8, 0), _pt(8, 4)],
            value: 3,
          ),
          SchematicPart(
            id: 'G1',
            type: PartType.vccs,
            pins: [_pt(12, 0), _pt(12, 4)],
            value: 0.5,
            control: SchematicControl.voltage([
              PinRef(part: 'V1', pin: 'a'),
              PinRef(part: 'V1', pin: 'b'),
            ]),
          ),
          SchematicPart(
            id: 'GND1',
            type: PartType.gnd,
            pins: [_pt(0, 4)],
          ),
        ],
        wires: const [],
      );

      expect(schematic.missingValueIds, isEmpty);
      expect(schematic.missingControlIds, equals(['E1', 'F1']));

      expect(
        () => toNetlist(schematic),
        throwsA(
          isA<MissingControl>()
              .having((e) => e, 'is CircuitError', isA<CircuitError>())
              .having((e) => e.involvedIds, 'involvedIds', equals(['E1', 'F1']))
              .having(
                (e) => e.message,
                'message',
                allOf(contains('E1'), contains('F1')),
              ),
        ),
      );
    });

    test('toNetlist prefers MissingValue while helpers return both lists', () {
      final schematic = Schematic(
        version: 2,
        parts: [
          SchematicPart(
            id: 'R1',
            type: PartType.r,
            pins: [_pt(0, 0), _pt(4, 0)],
            value: null,
          ),
          SchematicPart(
            id: 'E1',
            type: PartType.vcvs,
            pins: [_pt(4, 0), _pt(4, 4)],
            value: 2,
          ),
          SchematicPart(
            id: 'H1',
            type: PartType.ccvs,
            pins: [_pt(8, 0), _pt(8, 4)],
            value: null,
          ),
          SchematicPart(
            id: 'GND1',
            type: PartType.gnd,
            pins: [_pt(0, 4)],
          ),
        ],
        wires: const [],
      );

      expect(schematic.missingValueIds, equals(['R1', 'H1']));
      expect(schematic.missingControlIds, equals(['E1', 'H1']));

      expect(
        () => toNetlist(schematic),
        throwsA(
          isA<MissingValue>().having(
              (e) => e.involvedIds, 'involvedIds', equals(['R1', 'H1'])),
        ),
      );
    });
  });
}
