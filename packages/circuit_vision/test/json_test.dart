import 'dart:convert';

import 'package:circuit_vision/circuit_vision.dart';
import 'package:test/test.dart';

void main() {
  group('VisionInput JSON serialization', () {
    test('round-trips all fields, component kinds, junctions, texts, segments',
        () {
      final original = VisionInput(
        width: 1280,
        height: 960,
        components: [
          DetectedComponent(
            kind: DetectedComponentKind.resistor,
            box: PixelBox(100, 80, 220, 120),
            pins: [PixelPoint(100, 100), PixelPoint(220, 100)],
            score: 0.94,
          ),
          DetectedComponent(
            kind: DetectedComponentKind.voltageSource,
            box: PixelBox(40, 150, 100, 270),
            pins: [PixelPoint(70, 150), PixelPoint(70, 270)],
            score: 0.89,
            polarityKnown: false,
          ),
          DetectedComponent(
            kind: DetectedComponentKind.currentSource,
            box: PixelBox(300, 150, 360, 270),
            pins: [PixelPoint(330, 270), PixelPoint(330, 150)],
            score: 0.82,
          ),
          DetectedComponent(
            kind: DetectedComponentKind.dependentVoltageSource,
            box: PixelBox(450, 150, 510, 270),
            pins: [PixelPoint(480, 150), PixelPoint(480, 270)],
            score: 0.77,
            polarityKnown: false,
          ),
          DetectedComponent(
            kind: DetectedComponentKind.dependentCurrentSource,
            box: PixelBox(600, 150, 660, 270),
            pins: [PixelPoint(630, 270), PixelPoint(630, 150)],
            score: 0.73,
          ),
          DetectedComponent(
            kind: DetectedComponentKind.ground,
            box: PixelBox(310, 320, 350, 360),
            pins: [PixelPoint(330, 320)],
            score: 0.97,
          ),
          DetectedComponent(
            kind: DetectedComponentKind.unsupported,
            box: PixelBox(750, 100, 820, 180),
            pins: [
              PixelPoint(750, 140),
              PixelPoint(820, 120),
              PixelPoint(820, 160),
            ],
            score: 0.61,
          ),
          DetectedComponent(
            kind: DetectedComponentKind.unsupported,
            box: PixelBox(880, 100, 940, 160),
            pins: const [],
            score: 0.55,
          ),
        ],
        junctions: [
          DetectedJunction(point: PixelPoint(330, 100), score: 0.91),
          DetectedJunction(point: PixelPoint(330, 290.5), score: 0.86),
        ],
        texts: [
          DetectedText(box: PixelBox(130, 50, 190, 75)),
          DetectedText(box: PixelBox(10, 190, 38, 220)),
        ],
        segments: [
          DetectedSegment(
            p1: PixelPoint(70, 150),
            p2: PixelPoint(70, 100),
            score: 0.95,
          ),
          DetectedSegment(
            p1: PixelPoint(70, 100),
            p2: PixelPoint(100, 100),
            score: 0.92,
          ),
          DetectedSegment(
            p1: PixelPoint(220, 100),
            p2: PixelPoint(330, 100),
            score: 0.9,
          ),
        ],
      );

      final jsonMap = original.toJson();
      expect(jsonMap['version'], equals(1));

      final encoded = jsonEncode(jsonMap);
      final decoded = jsonDecode(encoded);
      final restored = VisionInput.fromJson(decoded);

      expect(restored, equals(original));
      expect(buildSchematic(restored), equals(buildSchematic(original)));
    });

    test('accepts integer numbers and defaults optional lists & polarityKnown',
        () {
      final restored = VisionInput.fromJson({
        'version': 1,
        'width': 640,
        'height': 480,
        'components': [
          {
            'kind': 'resistor',
            'box': {'left': 10, 'top': 20, 'right': 110, 'bottom': 60},
            'pins': [
              {'x': 10, 'y': 40},
              {'x': 110, 'y': 40},
            ],
            'score': 1,
          },
        ],
      });

      expect(restored.width, equals(640.0));
      expect(restored.height, equals(480.0));
      expect(restored.components.single.polarityKnown, isTrue);
      expect(restored.components.single.score, equals(1.0));
      expect(restored.junctions, isEmpty);
      expect(restored.texts, isEmpty);
      expect(restored.segments, isEmpty);
    });

    test('rejects invalid or missing schema version', () {
      for (final payload in <Object?>[
        {'width': 640, 'height': 480},
        {'version': 0, 'width': 640, 'height': 480},
        {'version': 2, 'width': 640, 'height': 480},
        {'version': '1', 'width': 640, 'height': 480},
        {'version': 1.5, 'width': 640, 'height': 480},
        {'version': null, 'width': 640, 'height': 480},
      ]) {
        expect(
          () => VisionInput.fromJson(payload),
          throwsA(isA<FormatException>()),
          reason: 'Expected FormatException for $payload',
        );
      }
    });

    test('rejects malformed payloads and invalid numbers', () {
      for (final payload in <Object?>[
        null,
        'not a map',
        [1, 2, 3],
        {123: 'bad key'},
        // Missing / non-positive / non-finite dimensions
        {'version': 1, 'width': 640},
        {'version': 1, 'height': 480},
        {'version': 1, 'width': 0, 'height': 480},
        {'version': 1, 'width': -10, 'height': 480},
        {'version': 1, 'width': double.nan, 'height': 480},
        {'version': 1, 'width': 640, 'height': double.infinity},
        {'version': 1, 'width': '640', 'height': 480},
        // Non-list collections
        {'version': 1, 'width': 640, 'height': 480, 'components': {}},
        {'version': 1, 'width': 640, 'height': 480, 'junctions': 'bad'},
        {'version': 1, 'width': 640, 'height': 480, 'texts': 42},
        {'version': 1, 'width': 640, 'height': 480, 'segments': true},
        // Unknown kind
        {
          'version': 1,
          'width': 640,
          'height': 480,
          'components': [
            {
              'kind': 'capacitor',
              'box': {'left': 0, 'top': 0, 'right': 10, 'bottom': 10},
              'pins': [
                {'x': 0, 'y': 5},
                {'x': 10, 'y': 5},
              ],
              'score': 0.9,
            },
          ],
        },
        // Inverted box
        {
          'version': 1,
          'width': 640,
          'height': 480,
          'components': [
            {
              'kind': 'resistor',
              'box': {'left': 50, 'top': 0, 'right': 10, 'bottom': 10},
              'pins': [
                {'x': 10, 'y': 5},
                {'x': 50, 'y': 5},
              ],
              'score': 0.9,
            },
          ],
        },
        // Invalid score
        {
          'version': 1,
          'width': 640,
          'height': 480,
          'components': [
            {
              'kind': 'resistor',
              'box': {'left': 0, 'top': 0, 'right': 10, 'bottom': 10},
              'pins': [
                {'x': 0, 'y': 5},
                {'x': 10, 'y': 5},
              ],
              'score': 1.2,
            },
          ],
        },
        // Wrong pin count
        {
          'version': 1,
          'width': 640,
          'height': 480,
          'components': [
            {
              'kind': 'resistor',
              'box': {'left': 0, 'top': 0, 'right': 10, 'bottom': 10},
              'pins': [
                {'x': 0, 'y': 5},
              ],
              'score': 0.9,
            },
          ],
        },
        // Wrong polarityKnown type
        {
          'version': 1,
          'width': 640,
          'height': 480,
          'components': [
            {
              'kind': 'voltageSource',
              'box': {'left': 0, 'top': 0, 'right': 10, 'bottom': 20},
              'pins': [
                {'x': 5, 'y': 0},
                {'x': 5, 'y': 20},
              ],
              'score': 0.9,
              'polarityKnown': 'false',
            },
          ],
        },
        // NaN inside segment coordinate
        {
          'version': 1,
          'width': 640,
          'height': 480,
          'segments': [
            {
              'p1': {'x': 0, 'y': double.nan},
              'p2': {'x': 10, 'y': 0},
              'score': 0.8,
            },
          ],
        },
        // Missing box inside text
        {
          'version': 1,
          'width': 640,
          'height': 480,
          'texts': [{}],
        },
        // Missing point inside junction
        {
          'version': 1,
          'width': 640,
          'height': 480,
          'junctions': [
            {'score': 0.9},
          ],
        },
        // Negative junction score
        {
          'version': 1,
          'width': 640,
          'height': 480,
          'junctions': [
            {
              'point': {'x': 10, 'y': 20},
              'score': -0.2,
            },
          ],
        },
      ]) {
        expect(
          () => VisionInput.fromJson(payload),
          throwsA(isA<FormatException>()),
          reason: 'Expected FormatException for $payload',
        );
      }
    });
  });
}
