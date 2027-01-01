import 'dart:convert';
import 'dart:io';

import 'package:circuit_core/circuit_core.dart';
import 'package:test/test.dart';

Matcher throwsFormatExceptionNaming(String field) => throwsA(
      isA<FormatException>().having(
        (e) => e.message,
        'message',
        contains(field),
      ),
    );

void main() {
  group('Schematic JSON round-trip', () {
    test('round-trips fixture with all types, wires, and default confidence',
        () {
      final raw =
          File('test/fixtures/schematic_sample.json').readAsStringSync();
      final decodedJson = jsonDecode(raw) as Map<String, dynamic>;

      final schematic = Schematic.fromJson(decodedJson);
      expect(schematic.version, 2);
      expect(schematic.queries, isEmpty);
      expect(schematic.parts.length, 8);
      expect(schematic.wires.length, 2);
      expect(
        schematic.parts.map((p) => p.type).toSet(),
        equals(
          PartType.values
              .where(
                (t) => t != PartType.opamp && t != PartType.c && t != PartType.l,
              )
              .toSet(),
        ),
      );

      final i1 = schematic.parts.firstWhere((p) => p.id == 'I1');
      expect(i1.confidence, 1.0);

      final e1 = schematic.parts.firstWhere((p) => p.id == 'E1');
      expect(
        e1.control,
        equals(
          SchematicControl.voltage([
            PinRef(part: 'V1', pin: 'a'),
            PinRef(part: 'V1', pin: 'b'),
          ]),
        ),
      );

      final gnd1 = schematic.parts.firstWhere((p) => p.id == 'GND1');
      expect(gnd1.type, PartType.gnd);
      expect(gnd1.pins, equals(const [GridPoint(0, 10)]));
      expect(gnd1.value, isNull);
      expect(gnd1.control, isNull);
      expect(gnd1.toJson().containsKey('value'), isFalse);
      expect(gnd1.toJson().containsKey('control'), isFalse);

      final reencoded = jsonEncode(schematic.toJson());
      final roundTripped = Schematic.fromJson(jsonDecode(reencoded));
      expect(roundTripped, equals(schematic));
      expect(roundTripped.toJson(), equals(schematic.toJson()));
    });

    test('round-trips empty parts and wires', () {
      final input = {
        'version': 2,
        'parts': <Object?>[],
        'wires': <Object?>[],
        'queries': <Object?>[],
      };
      final schematic = Schematic.fromJson(input);
      expect(schematic.parts, isEmpty);
      expect(schematic.wires, isEmpty);
      expect(schematic.queries, isEmpty);
      expect(schematic.toJson(), equals(input));
    });

    test('accepts boundary confidence values 0 and 1', () {
      final low = SchematicPart.fromJson({
        'id': 'R1',
        'type': 'R',
        'pins': [
          [0, 0],
          [1, 0],
        ],
        'value': 10,
        'confidence': 0,
      });
      final high = SchematicPart.fromJson({
        'id': 'R2',
        'type': 'R',
        'pins': [
          [0, 0],
          [1, 0],
        ],
        'value': 10,
        'confidence': 1,
      });
      expect(low.confidence, 0.0);
      expect(high.confidence, 1.0);
    });
  });

  group('Schematic validation errors', () {
    Map<String, Object?> validSchematic() => {
          'version': 1,
          'parts': [
            {
              'id': 'R1',
              'type': 'R',
              'pins': [
                [0, 0],
                [10, 0],
              ],
              'value': 100,
            },
          ],
          'wires': [
            [
              [0, 0],
              [10, 0],
            ],
          ],
        };

    test('rejects unsupported version', () {
      for (final badVersion in [0, 3, -1, '2', 2.0, null]) {
        final json = validSchematic()..['version'] = badVersion;
        expect(
          () => Schematic.fromJson(json),
          throwsFormatExceptionNaming('version'),
        );
      }
    });

    test('rejects missing top-level fields', () {
      for (final field in ['version', 'parts', 'wires']) {
        final json = validSchematic()..remove(field);
        expect(
          () => Schematic.fromJson(json),
          throwsFormatExceptionNaming(field),
        );
      }
    });

    test('rejects missing part fields', () {
      for (final field in ['id', 'type', 'pins']) {
        final part = <String, Object?>{
          'id': 'R1',
          'type': 'R',
          'pins': [
            [0, 0],
            [1, 0],
          ],
          'value': 10,
        }..remove(field);
        expect(
          () => SchematicPart.fromJson(part),
          throwsFormatExceptionNaming(field),
        );
      }
    });

    test('rejects unknown part type', () {
      expect(
        () => SchematicPart.fromJson({
          'id': 'C1',
          'type': 'C',
          'pins': [
            [0, 0],
            [1, 0],
          ],
          'value': 1e-6,
        }),
        throwsFormatExceptionNaming('type'),
      );
    });

    test('rejects pins length other than 2 and invalid coordinates', () {
      for (final badPins in [
        <Object?>[],
        [
          [0, 0],
        ],
        [
          [0, 0],
          [1, 0],
          [2, 0],
        ],
        [
          [0],
          [1, 0],
        ],
        [
          [0.5, 0],
          [1, 0],
        ],
        [
          ['0', 0],
          [1, 0],
        ],
      ]) {
        expect(
          () => SchematicPart.fromJson({
            'id': 'R1',
            'type': 'R',
            'pins': badPins,
            'value': 10,
          }),
          throwsFormatExceptionNaming('pins'),
        );
      }
    });

    test('validates GND pin count, no value, and no control', () {
      for (final badPins in [
        <Object?>[],
        [
          [0, 0],
          [1, 0],
        ],
      ]) {
        expect(
          () => SchematicPart.fromJson({
            'id': 'GND1',
            'type': 'GND',
            'pins': badPins,
          }),
          throwsFormatExceptionNaming('pins'),
        );
      }

      expect(
        () => SchematicPart.fromJson({
          'id': 'GND1',
          'type': 'GND',
          'pins': [
            [0, 0],
          ],
          'value': 0,
        }),
        throwsFormatExceptionNaming('value'),
      );

      expect(
        () => SchematicPart.fromJson({
          'id': 'GND1',
          'type': 'GND',
          'pins': [
            [0, 0],
          ],
          'control': {'current': 'R1'},
        }),
        throwsFormatExceptionNaming('control'),
      );
    });

    test('rejects node-name voltage controls and malformed point controls', () {
      expect(
        () => SchematicPart.fromJson({
          'id': 'E1',
          'type': 'VCVS',
          'pins': [
            [0, 0],
            [1, 0],
          ],
          'value': 2,
          'control': {
            'voltage': ['1', '0'],
          },
        }),
        throwsFormatExceptionNaming('control.voltage'),
      );

      expect(
        () => Schematic.fromJson({
          'version': 1,
          'parts': [
            {
              'id': 'E1',
              'type': 'VCVS',
              'pins': [
                [0, 0],
                [1, 0],
              ],
              'value': 2,
              'control': {
                'voltage': [
                  [0, 0],
                ],
              },
            },
          ],
          'wires': <Object?>[],
        }),
        throwsFormatExceptionNaming('control.voltage'),
      );
    });

    test('rejects resistor value <= 0', () {
      for (final badValue in [0, -5.0]) {
        expect(
          () => SchematicPart.fromJson({
            'id': 'R1',
            'type': 'R',
            'pins': [
              [0, 0],
              [1, 0],
            ],
            'value': badValue,
          }),
          throwsFormatExceptionNaming('value'),
        );
      }
    });

    test('rejects duplicate part id', () {
      final json = {
        'version': 2,
        'parts': [
          {
            'id': 'R1',
            'type': 'R',
            'pins': [
              [0, 0],
              [1, 0],
            ],
            'value': 10,
          },
          {
            'id': 'R1',
            'type': 'R',
            'pins': [
              [2, 0],
              [3, 0],
            ],
            'value': 20,
          },
        ],
        'wires': <Object?>[],
      };
      expect(
        () => Schematic.fromJson(json),
        throwsFormatExceptionNaming('id'),
      );
    });

    test('rejects unknown or GND control current reference', () {
      final missingRef = {
        'version': 2,
        'parts': [
          {
            'id': 'H1',
            'type': 'CCVS',
            'pins': [
              [0, 0],
              [1, 0],
            ],
            'value': 3,
            'control': {'current': 'NO_SUCH_PART'},
          },
        ],
        'wires': <Object?>[],
      };
      expect(
        () => Schematic.fromJson(missingRef),
        throwsFormatExceptionNaming('control'),
      );

      final gndRef = {
        'version': 2,
        'parts': [
          {
            'id': 'GND1',
            'type': 'GND',
            'pins': [
              [0, 0],
            ],
          },
          {
            'id': 'H1',
            'type': 'CCVS',
            'pins': [
              [0, 0],
              [1, 0],
            ],
            'value': 3,
            'control': {'current': 'GND1'},
          },
        ],
        'wires': <Object?>[],
      };
      expect(
        () => Schematic.fromJson(gndRef),
        throwsFormatExceptionNaming('control'),
      );
    });

    test('rejects invalid confidence values', () {
      for (final badConfidence in [-0.1, 1.1, double.nan, null, '0.5']) {
        expect(
          () => SchematicPart.fromJson({
            'id': 'R1',
            'type': 'R',
            'pins': [
              [0, 0],
              [1, 0],
            ],
            'value': 10,
            'confidence': badConfidence,
          }),
          throwsFormatExceptionNaming('confidence'),
        );
      }
    });

    test('rejects malformed wires', () {
      for (final badWires in [
        'not-a-list',
        ['not-a-wire'],
        [
          [
            [0, 1, 2],
          ],
        ],
        [
          [
            [1.5, 2],
          ],
        ],
      ]) {
        final json = validSchematic()..['wires'] = badWires;
        expect(
          () => Schematic.fromJson(json),
          throwsFormatExceptionNaming('wires'),
        );
      }
    });
  });
}
