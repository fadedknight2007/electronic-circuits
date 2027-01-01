import 'dart:convert';
import 'dart:io';

import 'package:circuit_core/circuit_core.dart';
import 'package:test/test.dart';

Matcher throwsFormatExceptionNaming(String field) => throwsA(
      isA<FormatException>()
          .having((e) => e.message, 'message', contains(field)),
    );

void main() {
  group('Netlist JSON round-trip', () {
    test('round-trips fixture containing every element type', () {
      final raw =
          File('test/fixtures/netlist_all_types.json').readAsStringSync();
      final decodedJson = jsonDecode(raw) as Map<String, dynamic>;

      final netlist = Netlist.fromJson(decodedJson);
      expect(netlist.version, 2);
      expect(netlist.queries, isEmpty);
      expect(netlist.ground, '0');
      expect(netlist.elements.length, 7);
      expect(
        netlist.elements.map((e) => e.type).toSet(),
        equals(
          ElementType.values
              .where(
                (t) =>
                    t != ElementType.opamp &&
                    t != ElementType.c &&
                    t != ElementType.l,
              )
              .toSet(),
        ),
      );

      final reencoded = jsonEncode(netlist.toJson());
      final roundTripped = Netlist.fromJson(jsonDecode(reencoded));
      expect(roundTripped, equals(netlist));
      expect(roundTripped.toJson(), equals(netlist.toJson()));
    });

    final cases = <String, Map<String, Object?>>{
      'R': {
        'id': 'R1',
        'type': 'R',
        'nodes': ['1', '0'],
        'value': 470.5,
      },
      'V': {
        'id': 'V1',
        'type': 'V',
        'nodes': ['1', '0'],
        'value': -12.0,
      },
      'I': {
        'id': 'I1',
        'type': 'I',
        'nodes': ['0', '1'],
        'value': 0.0,
      },
      'VCVS': {
        'id': 'E1',
        'type': 'VCVS',
        'nodes': ['2', '0'],
        'value': 2.0,
        'control': {
          'voltage': ['1', '0'],
        },
      },
      'VCCS': {
        'id': 'G1',
        'type': 'VCCS',
        'nodes': ['0', '2'],
        'value': 0.25,
        'control': {
          'voltage': ['1', '0'],
        },
      },
      'CCVS': {
        'id': 'H1',
        'type': 'CCVS',
        'nodes': ['2', '0'],
        'value': 10.0,
        'control': {'current': 'V1'},
      },
      'CCCS': {
        'id': 'F1',
        'type': 'CCCS',
        'nodes': ['0', '2'],
        'value': -3.0,
        'control': {'current': 'V1'},
      },
    };

    for (final entry in cases.entries) {
      test('round-trips element type ${entry.key}', () {
        final element = Element.fromJson(entry.value);
        final json = element.toJson();
        expect(json, equals(entry.value));
        expect(Element.fromJson(json), equals(element));
      });
    }

    test('round-trips custom ground name and empty elements', () {
      final input = {
        'version': 2,
        'ground': 'GND',
        'elements': <Object?>[],
        'queries': <Object?>[],
      };
      final netlist = Netlist.fromJson(input);
      expect(netlist.ground, 'GND');
      expect(netlist.elements, isEmpty);
      expect(netlist.queries, isEmpty);
      expect(netlist.toJson(), equals(input));
    });
  });

  group('Netlist validation errors', () {
    Map<String, Object?> validNetlist() => {
          'version': 1,
          'ground': '0',
          'elements': [
            {
              'id': 'V1',
              'type': 'V',
              'nodes': ['1', '0'],
              'value': 10,
            },
          ],
        };

    test('rejects unsupported version', () {
      for (final badVersion in [0, 3, -1, '2', 2.0, null]) {
        final json = validNetlist()..['version'] = badVersion;
        expect(
          () => Netlist.fromJson(json),
          throwsFormatExceptionNaming('version'),
        );
      }
    });

    test('rejects missing, empty, or invalid ground', () {
      final missing = validNetlist()..remove('ground');
      expect(
        () => Netlist.fromJson(missing),
        throwsFormatExceptionNaming('ground'),
      );

      for (final badGround in ['', '   ', null, 0]) {
        final json = validNetlist()..['ground'] = badGround;
        expect(
          () => Netlist.fromJson(json),
          throwsFormatExceptionNaming('ground'),
        );
      }
    });

    test('rejects missing top-level fields', () {
      for (final field in ['version', 'ground', 'elements']) {
        final json = validNetlist()..remove(field);
        expect(
          () => Netlist.fromJson(json),
          throwsFormatExceptionNaming(field),
        );
      }
    });

    test('rejects non-map netlist and element', () {
      expect(
        () => Netlist.fromJson(<Object?>[]),
        throwsFormatExceptionNaming('netlist'),
      );
      final json = validNetlist()..['elements'] = ['bad'];
      expect(
        () => Netlist.fromJson(json),
        throwsFormatExceptionNaming('element'),
      );
    });

    test('rejects missing element fields', () {
      for (final field in ['id', 'type', 'nodes', 'value']) {
        final element = <String, Object?>{
          'id': 'R1',
          'type': 'R',
          'nodes': ['1', '0'],
          'value': 100,
        }..remove(field);
        expect(
          () => Element.fromJson(element),
          throwsFormatExceptionNaming(field),
        );
      }
    });

    test('rejects unknown element type', () {
      final element = {
        'id': 'X1',
        'type': 'L',
        'nodes': ['1', '0'],
        'value': 1,
      };
      expect(
        () => Element.fromJson(element),
        throwsFormatExceptionNaming('type'),
      );

      final lowercase = {
        'id': 'R1',
        'type': 'r',
        'nodes': ['1', '0'],
        'value': 10,
      };
      expect(
        () => Element.fromJson(lowercase),
        throwsFormatExceptionNaming('type'),
      );
    });

    test('rejects nodes length other than 2 and empty node name', () {
      for (final badNodes in [
        <String>[],
        ['1'],
        ['1', '2', '3'],
        ['1', ''],
      ]) {
        final element = {
          'id': 'R1',
          'type': 'R',
          'nodes': badNodes,
          'value': 10,
        };
        expect(
          () => Element.fromJson(element),
          throwsFormatExceptionNaming('nodes'),
        );
      }
    });

    test('rejects resistor value <= 0', () {
      for (final badValue in [0, -0.0, -1, -100.5]) {
        final element = {
          'id': 'R1',
          'type': 'R',
          'nodes': ['1', '0'],
          'value': badValue,
        };
        expect(
          () => Element.fromJson(element),
          throwsFormatExceptionNaming('value'),
        );
      }
    });

    test('rejects non-finite element values', () {
      for (final badValue in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
        '10',
      ]) {
        final element = {
          'id': 'V1',
          'type': 'V',
          'nodes': ['1', '0'],
          'value': badValue,
        };
        expect(
          () => Element.fromJson(element),
          throwsFormatExceptionNaming('value'),
        );
      }
    });

    test('rejects duplicate element id', () {
      final json = {
        'version': 1,
        'ground': '0',
        'elements': [
          {
            'id': 'R1',
            'type': 'R',
            'nodes': ['1', '0'],
            'value': 10,
          },
          {
            'id': 'R1',
            'type': 'R',
            'nodes': ['2', '0'],
            'value': 20,
          },
        ],
      };
      expect(() => Netlist.fromJson(json), throwsFormatExceptionNaming('id'));
    });

    test('rejects unknown control reference', () {
      final json = {
        'version': 1,
        'ground': '0',
        'elements': [
          {
            'id': 'F1',
            'type': 'CCCS',
            'nodes': ['0', '1'],
            'value': 2,
            'control': {'current': 'MISSING'},
          },
        ],
      };
      expect(
        () => Netlist.fromJson(json),
        throwsFormatExceptionNaming('control'),
      );
    });

    test('rejects unknown control.voltage node reference', () {
      for (final badControlNodes in [
        ['MISSING', '0'],
        ['1', 'MISSING'],
      ]) {
        final json = {
          'version': 1,
          'ground': '0',
          'elements': [
            {
              'id': 'E1',
              'type': 'VCVS',
              'nodes': ['1', '0'],
              'value': 2,
              'control': {'voltage': badControlNodes},
            },
          ],
        };
        expect(
          () => Netlist.fromJson(json),
          throwsFormatExceptionNaming('control.voltage'),
        );
      }
    });

    test('allows control.voltage referencing ground even if unused in nodes',
        () {
      final json = {
        'version': 1,
        'ground': 'GND',
        'elements': [
          {
            'id': 'E1',
            'type': 'VCVS',
            'nodes': ['1', '2'],
            'value': 2,
            'control': {
              'voltage': ['1', 'GND'],
            },
          },
        ],
      };
      expect(() => Netlist.fromJson(json), returnsNormally);
    });

    test('rejects missing or mismatched control', () {
      for (final type in ['VCVS', 'VCCS', 'CCVS', 'CCCS']) {
        expect(
          () => Element.fromJson({
            'id': 'D1',
            'type': type,
            'nodes': ['1', '0'],
            'value': 2,
          }),
          throwsFormatExceptionNaming('control'),
        );
      }

      expect(
        () => Element.fromJson({
          'id': 'E1',
          'type': 'VCVS',
          'nodes': ['1', '0'],
          'value': 2,
          'control': {'current': 'V1'},
        }),
        throwsFormatExceptionNaming('control'),
      );

      expect(
        () => Element.fromJson({
          'id': 'F1',
          'type': 'CCCS',
          'nodes': ['1', '0'],
          'value': 2,
          'control': {
            'voltage': ['1', '0'],
          },
        }),
        throwsFormatExceptionNaming('control'),
      );

      expect(
        () => Element.fromJson({
          'id': 'R1',
          'type': 'R',
          'nodes': ['1', '0'],
          'value': 10,
          'control': {'current': 'V1'},
        }),
        throwsFormatExceptionNaming('control'),
      );
    });

    test('rejects malformed control objects', () {
      expect(
        () => Control.fromJson(<String, Object?>{}),
        throwsFormatExceptionNaming('control'),
      );
      expect(
        () => Control.fromJson({
          'voltage': ['1', '0'],
          'current': 'V1',
        }),
        throwsFormatExceptionNaming('control'),
      );
      expect(
        () => Control.fromJson({
          'voltage': ['1'],
        }),
        throwsFormatExceptionNaming('control.voltage'),
      );
      expect(
        () => Control.fromJson({'current': ''}),
        throwsFormatExceptionNaming('control.current'),
      );
    });
  });
}
