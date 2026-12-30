import 'package:circuit_core/circuit_core.dart';
import 'package:circuit_vision/circuit_vision.dart';
import 'package:test/test.dart';

DetectedComponent _comp(
  DetectedComponentKind kind,
  PixelPoint a,
  PixelPoint b, {
  double score = 0.9,
  bool polarityKnown = true,
}) {
  final minX = a.x < b.x ? a.x : b.x;
  final maxX = a.x > b.x ? a.x : b.x;
  final minY = a.y < b.y ? a.y : b.y;
  final maxY = a.y > b.y ? a.y : b.y;
  return DetectedComponent(
    kind: kind,
    box: PixelBox(minX - 10, minY - 10, maxX + 10, maxY + 10),
    pins: [a, b],
    score: score,
    polarityKnown: polarityKnown,
  );
}

DetectedComponent _gnd(PixelPoint p, {double score = 0.95}) =>
    DetectedComponent(
      kind: DetectedComponentKind.ground,
      box: PixelBox(p.x - 10, p.y - 5, p.x + 10, p.y + 15),
      pins: [p],
      score: score,
    );

void main() {
  group('Invalid numeric input throws FormatException', () {
    test('rejects NaN, infinity, negative dimensions, and bad scores', () {
      expect(() => PixelPoint(double.nan, 0), throwsA(isA<FormatException>()));
      expect(
        () => PixelPoint(0, double.infinity),
        throwsA(isA<FormatException>()),
      );
      expect(() => PixelBox(10, 0, 5, 10), throwsA(isA<FormatException>()));
      expect(() => PixelBox(0, 10, 10, 5), throwsA(isA<FormatException>()));
      expect(
        () => VisionInput(width: 0, height: 100),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => VisionInput(width: 100, height: -5),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => DetectedSegment(
          p1: PixelPoint(0, 0),
          p2: PixelPoint(10, 0),
          score: 1.2,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => DetectedJunction(point: PixelPoint(0, 0), score: -0.1),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => DetectedComponent(
          kind: DetectedComponentKind.resistor,
          box: PixelBox(0, 0, 10, 10),
          pins: [PixelPoint(0, 0)],
          score: 0.5,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => VisionConfig(maxOrthoAngleDegrees: 45),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('One hand-written test per VisionWarningCode', () {
    test('noComponents when input has no accepted 2-pin components', () {
      final result = buildSchematic(
        VisionInput(
          width: 400,
          height: 300,
          components: [_gnd(PixelPoint(100, 100))],
        ),
      );
      expect(result.schematic.parts, isEmpty);
      expect(result.schematic.wires, isEmpty);
      expect(result.sourceBoxes, isEmpty);
      expect(
        result.warnings.map((w) => w.code),
        contains(VisionWarningCode.noComponents),
      );
    });

    test('lowScoreDropped drops components and segments below minScore', () {
      final result = buildSchematic(
        VisionInput(
          width: 400,
          height: 300,
          components: [
            _comp(
              DetectedComponentKind.resistor,
              PixelPoint(100, 100),
              PixelPoint(200, 100),
              score: 0.9,
            ),
            _comp(
              DetectedComponentKind.voltageSource,
              PixelPoint(100, 200),
              PixelPoint(200, 200),
              score: 0.2,
            ),
            _gnd(PixelPoint(200, 100)),
          ],
          segments: [
            DetectedSegment(
              p1: PixelPoint(100, 100),
              p2: PixelPoint(100, 200),
              score: 0.1,
            ),
          ],
        ),
      );
      expect(result.schematic.parts.map((p) => p.id), equals(['R1', 'GND1']));
      expect(
        result.warnings
            .where((w) => w.code == VisionWarningCode.lowScoreDropped)
            .length,
        equals(2),
      );
    });

    test('unsupported emits warning and creates no part', () {
      final result = buildSchematic(
        VisionInput(
          width: 400,
          height: 300,
          components: [
            _comp(
              DetectedComponentKind.resistor,
              PixelPoint(100, 100),
              PixelPoint(200, 100),
            ),
            DetectedComponent(
              kind: DetectedComponentKind.unsupported,
              box: PixelBox(250, 80, 320, 140),
              pins: [
                PixelPoint(250, 100),
                PixelPoint(320, 100),
                PixelPoint(285, 140),
              ],
              score: 0.95,
            ),
            _gnd(PixelPoint(200, 100)),
          ],
        ),
      );
      expect(result.schematic.parts.length, equals(2));
      expect(
        result.warnings
            .where((w) => w.code == VisionWarningCode.unsupported)
            .length,
        equals(1),
      );
    });

    test('diagonalSegment drops non-orthogonal segment with warning', () {
      final result = buildSchematic(
        VisionInput(
          width: 400,
          height: 300,
          components: [
            _comp(
              DetectedComponentKind.resistor,
              PixelPoint(100, 100),
              PixelPoint(200, 100),
            ),
            _gnd(PixelPoint(100, 100)),
          ],
          segments: [
            // 45 degrees -> clearly diagonal (> 10 degrees).
            DetectedSegment(
              p1: PixelPoint(100, 100),
              p2: PixelPoint(200, 200),
              score: 0.9,
            ),
            // ~5 degrees -> snapped to horizontal (<= 10 degrees).
            DetectedSegment(
              p1: PixelPoint(200, 100),
              p2: PixelPoint(300, 108),
              score: 0.9,
            ),
          ],
        ),
      );
      expect(
        result.warnings
            .where((w) => w.code == VisionWarningCode.diagonalSegment)
            .length,
        equals(1),
      );
      expect(result.schematic.wires.length, equals(1));
    });

    test(
      'degenerateComponent drops 2-pin part whose pins snap to one point',
      () {
        final result = buildSchematic(
          VisionInput(
            width: 400,
            height: 300,
            components: [
              _comp(
                DetectedComponentKind.resistor,
                PixelPoint(50, 100),
                PixelPoint(150, 100),
              ),
              _comp(
                DetectedComponentKind.resistor,
                PixelPoint(250, 100),
                PixelPoint(350, 100),
              ),
              // Tiny 5px component (0.05 L) -> snaps to same grid point.
              _comp(
                DetectedComponentKind.voltageSource,
                PixelPoint(200, 200),
                PixelPoint(205, 200),
              ),
              _gnd(PixelPoint(150, 100)),
            ],
          ),
        );
        expect(
          result.schematic.parts.where((p) => p.type == PartType.v),
          isEmpty,
        );
        expect(
          result.warnings
              .where((w) => w.code == VisionWarningCode.degenerateComponent)
              .length,
          equals(1),
        );
      },
    );

    test('unconnectedCrossing keeps crossing unconnected without junction', () {
      final noJunction = buildSchematic(
        VisionInput(
          width: 400,
          height: 400,
          components: [
            _comp(
              DetectedComponentKind.resistor,
              PixelPoint(100, 100),
              PixelPoint(200, 100),
            ),
            _gnd(PixelPoint(100, 100)),
          ],
          segments: [
            DetectedSegment(
              p1: PixelPoint(100, 200),
              p2: PixelPoint(300, 200),
              score: 0.9,
            ),
            DetectedSegment(
              p1: PixelPoint(200, 100),
              p2: PixelPoint(200, 300),
              score: 0.9,
            ),
          ],
        ),
      );
      expect(
        noJunction.warnings
            .where((w) => w.code == VisionWarningCode.unconnectedCrossing)
            .length,
        equals(1),
      );
      // No vertex inserted on the crossing wire.
      expect(noJunction.schematic.wires.every((w) => w.length == 2), isTrue);

      final withJunction = buildSchematic(
        VisionInput(
          width: 400,
          height: 400,
          components: [
            _comp(
              DetectedComponentKind.resistor,
              PixelPoint(100, 100),
              PixelPoint(200, 100),
            ),
            _gnd(PixelPoint(100, 100)),
          ],
          segments: [
            DetectedSegment(
              p1: PixelPoint(100, 200),
              p2: PixelPoint(300, 200),
              score: 0.9,
            ),
            DetectedSegment(
              p1: PixelPoint(200, 100),
              p2: PixelPoint(200, 300),
              score: 0.9,
            ),
          ],
          junctions: [
            DetectedJunction(point: PixelPoint(204, 198), score: 0.95),
          ],
        ),
      );
      expect(
        withJunction.warnings.where(
          (w) => w.code == VisionWarningCode.unconnectedCrossing,
        ),
        isEmpty,
      );
      expect(
        withJunction.warnings.where(
          (w) => w.code == VisionWarningCode.unusedJunction,
        ),
        isEmpty,
      );
      // Both wires have an inserted vertex at the crossing.
      expect(withJunction.schematic.wires.every((w) => w.length == 3), isTrue);
    });

    test('unusedJunction warns for isolated junction dot', () {
      final result = buildSchematic(
        VisionInput(
          width: 400,
          height: 300,
          components: [
            _comp(
              DetectedComponentKind.resistor,
              PixelPoint(100, 100),
              PixelPoint(200, 100),
            ),
            _gnd(PixelPoint(100, 100)),
          ],
          junctions: [
            DetectedJunction(point: PixelPoint(320, 220), score: 0.9),
          ],
        ),
      );
      expect(
        result.warnings
            .where((w) => w.code == VisionWarningCode.unusedJunction)
            .length,
        equals(1),
      );
    });

    test('danglingPin warns when a pin touches no wire or other pin', () {
      final result = buildSchematic(
        VisionInput(
          width: 400,
          height: 300,
          components: [
            _comp(
              DetectedComponentKind.resistor,
              PixelPoint(100, 100),
              PixelPoint(200, 100),
            ),
            _gnd(PixelPoint(100, 100)),
          ],
        ),
      );
      final dangling = result.warnings
          .where((w) => w.code == VisionWarningCode.danglingPin)
          .toList();
      expect(dangling.length, equals(1));
      expect(dangling.single.partIds, equals(['R1']));
    });

    test('noGround warns and never invents a ground part', () {
      final result = buildSchematic(
        VisionInput(
          width: 400,
          height: 300,
          components: [
            _comp(
              DetectedComponentKind.voltageSource,
              PixelPoint(100, 100),
              PixelPoint(100, 200),
            ),
            _comp(
              DetectedComponentKind.resistor,
              PixelPoint(200, 100),
              PixelPoint(200, 200),
            ),
          ],
          segments: [
            DetectedSegment(
              p1: PixelPoint(100, 100),
              p2: PixelPoint(200, 100),
              score: 0.9,
            ),
            DetectedSegment(
              p1: PixelPoint(100, 200),
              p2: PixelPoint(200, 200),
              score: 0.9,
            ),
          ],
        ),
      );
      expect(
        result.schematic.parts.any((p) => p.type == PartType.gnd),
        isFalse,
      );
      expect(
        result.warnings.map((w) => w.code),
        contains(VisionWarningCode.noGround),
      );
    });

    test('polarityUnknown warns when polarityKnown is false', () {
      final result = buildSchematic(
        VisionInput(
          width: 400,
          height: 300,
          components: [
            _comp(
              DetectedComponentKind.voltageSource,
              PixelPoint(100, 100),
              PixelPoint(100, 200),
              polarityKnown: false,
            ),
            _gnd(PixelPoint(100, 200)),
          ],
        ),
      );
      final warnings = result.warnings
          .where((w) => w.code == VisionWarningCode.polarityUnknown)
          .toList();
      expect(warnings.length, equals(1));
      expect(warnings.single.partIds, equals(['V1']));
    });

    test('controlKindUnknown warns on every dependent source', () {
      final result = buildSchematic(
        VisionInput(
          width: 500,
          height: 300,
          components: [
            _comp(
              DetectedComponentKind.dependentVoltageSource,
              PixelPoint(100, 100),
              PixelPoint(100, 200),
            ),
            _comp(
              DetectedComponentKind.dependentCurrentSource,
              PixelPoint(250, 100),
              PixelPoint(250, 200),
            ),
            _gnd(PixelPoint(100, 200)),
          ],
        ),
      );
      final e1 = result.schematic.parts.firstWhere((p) => p.id == 'E1');
      final g1 = result.schematic.parts.firstWhere((p) => p.id == 'G1');
      expect(e1.type, PartType.vcvs);
      expect(e1.value, isNull);
      expect(e1.control, isNull);
      expect(g1.type, PartType.vccs);
      expect(g1.value, isNull);
      expect(g1.control, isNull);

      final ctrlWarnings = result.warnings
          .where((w) => w.code == VisionWarningCode.controlKindUnknown)
          .toList();
      expect(
        ctrlWarnings.map((w) => w.partIds.single).toList(),
        equals(['E1', 'G1']),
      );
    });
  });

  group('Algorithm edge cases (NMS, collinear merge, short removal)', () {
    test('NMS keeps higher score when IoU > 0.5', () {
      final result = buildSchematic(
        VisionInput(
          width: 400,
          height: 300,
          components: [
            DetectedComponent(
              kind: DetectedComponentKind.resistor,
              box: PixelBox(100, 100, 200, 140),
              pins: [PixelPoint(100, 120), PixelPoint(200, 120)],
              score: 0.6,
            ),
            DetectedComponent(
              kind: DetectedComponentKind.voltageSource,
              box: PixelBox(102, 102, 202, 142),
              pins: [PixelPoint(102, 122), PixelPoint(202, 122)],
              score: 0.9,
            ),
            _gnd(PixelPoint(100, 120)),
          ],
        ),
      );
      expect(result.schematic.parts.map((p) => p.id), equals(['V1', 'GND1']));
      expect(result.schematic.parts.first.confidence, equals(0.9));
    });

    test('Step 4 trims wire running across a resistor body', () {
      final result = buildSchematic(
        VisionInput(
          width: 500,
          height: 300,
          components: [
            _comp(
              DetectedComponentKind.resistor,
              PixelPoint(160, 100),
              PixelPoint(240, 100),
            ),
            _gnd(PixelPoint(80, 100)),
          ],
          segments: [
            // Shorts straight across R1 from 80 to 320.
            DetectedSegment(
              p1: PixelPoint(80, 100),
              p2: PixelPoint(320, 100),
              score: 0.95,
            ),
          ],
        ),
      );
      final r1 = result.schematic.parts.firstWhere((p) => p.id == 'R1');
      final net = toNetlist(
        Schematic(
          version: 2,
          parts: [
            for (final p in result.schematic.parts)
              SchematicPart(
                id: p.id,
                type: p.type,
                pins: p.pins,
                value: p.type == PartType.gnd ? null : 1000,
              ),
          ],
          wires: result.schematic.wires,
        ),
      );
      expect(
        net.nodeOfPoint[r1.pins[0]],
        isNot(equals(net.nodeOfPoint[r1.pins[1]])),
      );
    });

    test('Step 3 does not merge collinear fragments across a component', () {
      final result = buildSchematic(
        VisionInput(
          width: 600,
          height: 300,
          components: [
            // Large reference resistor sets L = 400 so 0.25 L = 100.
            _comp(
              DetectedComponentKind.resistor,
              PixelPoint(0, 250),
              PixelPoint(400, 250),
            ),
            // Small resistor spanning [200, 260] (gap = 60 < 0.25 L = 100).
            _comp(
              DetectedComponentKind.resistor,
              PixelPoint(200, 100),
              PixelPoint(260, 100),
            ),
            _gnd(PixelPoint(100, 100)),
          ],
          segments: [
            DetectedSegment(
              p1: PixelPoint(100, 100),
              p2: PixelPoint(200, 100),
              score: 0.95,
            ),
            DetectedSegment(
              p1: PixelPoint(260, 100),
              p2: PixelPoint(360, 100),
              score: 0.95,
            ),
          ],
        ),
      );
      expect(result.schematic.wires.length, equals(2));
    });
  });
}
