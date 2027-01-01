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
  group('Pin names table', () {
    test('defines a/b for two-terminal parts and g for GND', () {
      for (final type in PartType.values) {
        final tableNames = partPinNames[type];
        expect(tableNames, isNotNull);
        expect(type.pinNames, equals(tableNames));
        expect(type.pinCount, equals(tableNames!.length));
        if (type == PartType.gnd) {
          expect(tableNames, equals(['g']));
        } else if (type == PartType.opamp) {
          expect(tableNames, equals(['inp', 'inn', 'out']));
        } else {
          expect(tableNames, equals(['a', 'b']));
        }
      }
    });
  });

  group('Schematic v2 round-trip and validation', () {
    test('round-trips spec v2 schematic with null value, pin refs, and queries',
        () {
      final json = {
        'version': 2,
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
            'value': null,
          },
          {
            'id': 'R2',
            'type': 'R',
            'pins': [
              [4, 0],
              [4, 4],
            ],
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
                {'part': 'R1', 'pin': 'a'},
                {'part': 'R1', 'pin': 'b'},
              ],
            },
          },
          {
            'id': 'G',
            'type': 'GND',
            'pins': [
              [0, 4],
            ],
          },
        ],
        'wires': [
          [
            [0, 4],
            [8, 4],
          ],
        ],
        'queries': [
          {
            'kind': 'voltage',
            'between': [
              {'part': 'R1', 'pin': 'b'},
              {'part': 'G', 'pin': 'g'},
            ],
          },
          {'kind': 'current', 'element': 'R1'},
          {'kind': 'power', 'element': 'V1'},
          {
            'kind': 'thevenin',
            'port': [
              {'part': 'R1', 'pin': 'b'},
              {'part': 'G', 'pin': 'g'},
            ],
          },
          {
            'kind': 'norton',
            'port': [
              {'part': 'R1', 'pin': 'b'},
              {'part': 'G', 'pin': 'g'},
            ],
            'exclude': ['R2'],
          },
        ],
      };

      final schematic = Schematic.fromJson(json);
      expect(schematic.version, 2);
      final r1 = schematic.parts.firstWhere((p) => p.id == 'R1');
      final r2 = schematic.parts.firstWhere((p) => p.id == 'R2');
      expect(r1.value, isNull);
      expect(r2.value, isNull);
      expect(schematic.queries.length, 5);
      final th = schematic.queries[3] as SchematicTheveninQuery;
      expect(th.exclude, isEmpty);
      final nr = schematic.queries[4] as SchematicNortonQuery;
      expect(nr.exclude, equals(['R2']));

      final encoded = schematic.toJson();
      expect(encoded['version'], 2);
      final restored = Schematic.fromJson(jsonDecode(jsonEncode(encoded)));
      expect(restored, equals(schematic));
      expect(restored.toJson(), equals(encoded));
    });

    test('rejects reserved "__" prefix on part and element ids', () {
      expect(
        () => SchematicPart.fromJson({
          'id': '__isc',
          'type': 'V',
          'pins': [
            [0, 0],
            [0, 1],
          ],
          'value': 0,
        }),
        throwsFormatExceptionNaming('id'),
      );

      expect(
        () => Element.fromJson({
          'id': '__test',
          'type': 'I',
          'nodes': ['0', '1'],
          'value': 1,
        }),
        throwsFormatExceptionNaming('id'),
      );

      expect(
        () => SchematicPart(
          id: '__bad',
          type: PartType.r,
          pins: const [GridPoint(0, 0), GridPoint(1, 0)],
          value: 10,
        ),
        throwsFormatExceptionNaming('id'),
      );
    });

    test('rejects missing part or invalid pin in voltage control and queries',
        () {
      Map<String, Object?> base() => {
            'version': 2,
            'parts': [
              {
                'id': 'R1',
                'type': 'R',
                'pins': [
                  [0, 0],
                  [4, 0],
                ],
                'value': 100,
              },
              {
                'id': 'G',
                'type': 'GND',
                'pins': [
                  [0, 0],
                ],
              },
            ],
            'wires': <Object?>[],
          };

      // Missing part in control.voltage
      final badCtrlPart = base()
        ..['parts'] = [
          ...(base()['parts']! as List<Object?>),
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
                {'part': 'MISSING', 'pin': 'a'},
                {'part': 'G', 'pin': 'g'},
              ],
            },
          },
        ];
      expect(
        () => Schematic.fromJson(badCtrlPart),
        throwsFormatExceptionNaming('control.voltage'),
      );

      // Wrong pin name for GND in control.voltage
      final badCtrlPin = base()
        ..['parts'] = [
          ...(base()['parts']! as List<Object?>),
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
                {'part': 'R1', 'pin': 'a'},
                {'part': 'G', 'pin': 'a'},
              ],
            },
          },
        ];
      expect(
        () => Schematic.fromJson(badCtrlPin),
        throwsFormatExceptionNaming('control.voltage'),
      );

      // Wrong pin name for resistor in voltage query
      final badBetweenPin = base()
        ..['queries'] = [
          {
            'kind': 'voltage',
            'between': [
              {'part': 'R1', 'pin': 'g'},
              {'part': 'G', 'pin': 'g'},
            ],
          },
        ];
      expect(
        () => Schematic.fromJson(badBetweenPin),
        throwsFormatExceptionNaming('between'),
      );

      // Missing part in thevenin port query
      final badPortPart = base()
        ..['queries'] = [
          {
            'kind': 'thevenin',
            'port': [
              {'part': 'NOPE', 'pin': 'a'},
              {'part': 'G', 'pin': 'g'},
            ],
          },
        ];
      expect(
        () => Schematic.fromJson(badPortPart),
        throwsFormatExceptionNaming('port'),
      );

      // GND or missing element in current/power/exclude
      final gndCurrentQuery = base()
        ..['queries'] = [
          {'kind': 'current', 'element': 'G'},
        ];
      expect(
        () => Schematic.fromJson(gndCurrentQuery),
        throwsFormatExceptionNaming('element'),
      );

      final badExcludeQuery = base()
        ..['queries'] = [
          {
            'kind': 'norton',
            'port': [
              {'part': 'R1', 'pin': 'a'},
              {'part': 'G', 'pin': 'g'},
            ],
            'exclude': ['MISSING'],
          },
        ];
      expect(
        () => Schematic.fromJson(badExcludeQuery),
        throwsFormatExceptionNaming('exclude'),
      );
    });

    test('still rejects non-positive R value and GND value when present', () {
      expect(
        () => SchematicPart.fromJson({
          'id': 'R1',
          'type': 'R',
          'pins': [
            [0, 0],
            [1, 0],
          ],
          'value': 0,
        }),
        throwsFormatExceptionNaming('value'),
      );

      expect(
        () => SchematicPart.fromJson({
          'id': 'G',
          'type': 'GND',
          'pins': [
            [0, 0],
          ],
          'value': null,
        }),
        returnsNormally,
      );

      expect(
        () => SchematicPart.fromJson({
          'id': 'G',
          'type': 'GND',
          'pins': [
            [0, 0],
          ],
          'value': 1,
        }),
        throwsFormatExceptionNaming('value'),
      );
    });
  });

  group('Netlist v2 round-trip and validation', () {
    test('round-trips all 5 query kinds and defaults queries/exclude', () {
      final json = {
        'version': 2,
        'ground': '0',
        'elements': [
          {
            'id': 'V1',
            'type': 'V',
            'nodes': ['1', '0'],
            'value': 10,
          },
          {
            'id': 'R1',
            'type': 'R',
            'nodes': ['1', '2'],
            'value': 2000,
          },
          {
            'id': 'RL',
            'type': 'R',
            'nodes': ['2', '0'],
            'value': 1000,
          },
        ],
        'queries': [
          {
            'kind': 'voltage',
            'between': ['2', '0'],
          },
          {'kind': 'current', 'element': 'R1'},
          {'kind': 'power', 'element': 'RL'},
          {
            'kind': 'thevenin',
            'port': ['2', '0'],
            'exclude': ['RL'],
          },
          {
            'kind': 'norton',
            'port': ['2', '0'],
          },
        ],
      };

      final netlist = Netlist.fromJson(json);
      expect(netlist.version, 2);
      expect(netlist.queries.length, 5);
      expect((netlist.queries[4] as NetlistNortonQuery).exclude, isEmpty);

      final roundTripped = Netlist.fromJson(jsonDecode(jsonEncode(netlist.toJson())));
      expect(roundTripped, equals(netlist));
      expect(roundTripped.toJson(), equals(netlist.toJson()));
    });

    test('rejects unknown query kind, unknown node, and unknown element', () {
      Map<String, Object?> base() => {
            'version': 2,
            'ground': '0',
            'elements': [
              {
                'id': 'R1',
                'type': 'R',
                'nodes': ['1', '0'],
                'value': 10,
              },
            ],
          };

      expect(
        () => Netlist.fromJson(
          base()
            ..['queries'] = [
              {'kind': 'ac_sweep'},
            ],
        ),
        throwsFormatExceptionNaming('kind'),
      );

      expect(
        () => Netlist.fromJson(
          base()
            ..['queries'] = [
              {
                'kind': 'voltage',
                'between': ['99', '0'],
              },
            ],
        ),
        throwsFormatExceptionNaming('between'),
      );

      expect(
        () => Netlist.fromJson(
          base()
            ..['queries'] = [
              {'kind': 'power', 'element': 'MISSING'},
            ],
        ),
        throwsFormatExceptionNaming('element'),
      );
    });
  });

  group('v1 to v2 migration', () {
    test('all v1 fixtures migrate to version 2 and serialize as version 2', () {
      final rawSchem =
          File('test/fixtures/schematic_sample.json').readAsStringSync();
      final schem = Schematic.fromJson(jsonDecode(rawSchem));
      expect(schem.version, 2);
      expect(schem.toJson()['version'], 2);
      expect(schem.queries, isEmpty);

      final rawNet =
          File('test/fixtures/netlist_all_types.json').readAsStringSync();
      final net = Netlist.fromJson(jsonDecode(rawNet));
      expect(net.version, 2);
      expect(net.toJson()['version'], 2);
      expect(net.queries, isEmpty);
    });

    test('single-model constructors reject version 1', () {
      expect(
        () => Schematic(version: 1, parts: const [], wires: const []),
        throwsFormatExceptionNaming('version'),
      );
      expect(
        () => Netlist(version: 1, ground: '0', elements: const []),
        throwsFormatExceptionNaming('version'),
      );
    });
  });
}
