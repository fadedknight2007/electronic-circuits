import 'dart:math' as math;

import 'package:circuit_vision/circuit_vision.dart';
import 'package:test/test.dart';

void main() {
  test(
    'shuffled input and swapped segment endpoints produce identical output',
    () {
      final components = [
        DetectedComponent(
          kind: DetectedComponentKind.voltageSource,
          box: PixelBox(40, 80, 60, 220),
          pins: [PixelPoint(50, 100), PixelPoint(50, 200)],
          score: 0.95,
        ),
        DetectedComponent(
          kind: DetectedComponentKind.resistor,
          box: PixelBox(130, 40, 270, 60),
          pins: [PixelPoint(150, 50), PixelPoint(250, 50)],
          score: 0.88,
        ),
        DetectedComponent(
          kind: DetectedComponentKind.dependentVoltageSource,
          box: PixelBox(340, 80, 360, 220),
          pins: [PixelPoint(350, 100), PixelPoint(350, 200)],
          score: 0.81,
          polarityKnown: false,
        ),
        DetectedComponent(
          kind: DetectedComponentKind.dependentCurrentSource,
          box: PixelBox(440, 80, 460, 220),
          pins: [PixelPoint(450, 100), PixelPoint(450, 200)],
          score: 0.85,
        ),
        DetectedComponent(
          kind: DetectedComponentKind.ground,
          box: PixelBox(190, 240, 210, 265),
          pins: [PixelPoint(200, 250)],
          score: 0.99,
        ),
        DetectedComponent(
          kind: DetectedComponentKind.unsupported,
          box: PixelBox(500, 40, 540, 80),
          pins: [PixelPoint(500, 60), PixelPoint(540, 60), PixelPoint(520, 80)],
          score: 0.77,
        ),
        DetectedComponent(
          kind: DetectedComponentKind.resistor,
          box: PixelBox(20, 20, 40, 40),
          pins: [PixelPoint(25, 25), PixelPoint(35, 35)],
          score: 0.1,
        ),
      ];

      final segments = [
        DetectedSegment(
          p1: PixelPoint(50, 100),
          p2: PixelPoint(50, 50),
          score: 0.9,
        ),
        DetectedSegment(
          p1: PixelPoint(50, 50),
          p2: PixelPoint(150, 50),
          score: 0.9,
        ),
        DetectedSegment(
          p1: PixelPoint(250, 50),
          p2: PixelPoint(350, 50),
          score: 0.9,
        ),
        DetectedSegment(
          p1: PixelPoint(350, 50),
          p2: PixelPoint(350, 100),
          score: 0.9,
        ),
        DetectedSegment(
          p1: PixelPoint(50, 200),
          p2: PixelPoint(50, 250),
          score: 0.9,
        ),
        DetectedSegment(
          p1: PixelPoint(50, 250),
          p2: PixelPoint(450, 250),
          score: 0.9,
        ),
        DetectedSegment(
          p1: PixelPoint(100, 180),
          p2: PixelPoint(300, 180),
          score: 0.9,
        ),
        DetectedSegment(
          p1: PixelPoint(200, 120),
          p2: PixelPoint(200, 250),
          score: 0.9,
        ),
        DetectedSegment(
          p1: PixelPoint(400, 100),
          p2: PixelPoint(450, 150),
          score: 0.9,
        ),
      ];

      final junctions = [
        DetectedJunction(point: PixelPoint(200, 180), score: 0.9),
        DetectedJunction(point: PixelPoint(560, 220), score: 0.8),
      ];

      final texts = [
        DetectedText(box: PixelBox(10, 10, 30, 20)),
        DetectedText(box: PixelBox(200, 20, 240, 35)),
      ];

      final baseline = buildSchematic(
        VisionInput(
          width: 640,
          height: 480,
          components: components,
          segments: segments,
          junctions: junctions,
          texts: texts,
        ),
      );

      final rng = math.Random(42);
      for (var i = 0; i < 30; i++) {
        final shuffledComponents = List<DetectedComponent>.from(components)
          ..shuffle(rng);
        final shuffledSegments = [
          for (final s in segments)
            rng.nextBool()
                ? DetectedSegment(p1: s.p2, p2: s.p1, score: s.score)
                : s,
        ]..shuffle(rng);
        final shuffledJunctions = List<DetectedJunction>.from(junctions)
          ..shuffle(rng);
        final shuffledTexts = List<DetectedText>.from(texts)..shuffle(rng);

        final result = buildSchematic(
          VisionInput(
            width: 640,
            height: 480,
            components: shuffledComponents,
            segments: shuffledSegments,
            junctions: shuffledJunctions,
            texts: shuffledTexts,
          ),
        );

        expect(result, equals(baseline), reason: 'shuffle $i differed');
      }
    },
  );
}
