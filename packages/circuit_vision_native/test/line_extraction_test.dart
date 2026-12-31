import 'dart:math' as math;
import 'dart:typed_data';

import 'package:circuit_vision/circuit_vision.dart';
import 'package:circuit_vision_native/circuit_vision_native.dart';
import 'package:dartcv4/dartcv.dart' as cv;
import 'package:test/test.dart';

Uint8List _renderSyntheticPng(
  int width,
  int height,
  void Function(cv.Mat canvas) draw,
) {
  final canvas = cv.Mat.fromScalar(
    height,
    width,
    cv.MatType.CV_8UC3,
    cv.Scalar(255, 255, 255, 0),
  );
  try {
    draw(canvas);
    final (ok, png) = cv.imencode('.png', canvas);
    expect(ok, isTrue);
    return png;
  } finally {
    canvas.dispose();
  }
}

/// Checks that [actual] contains a segment matching `(x1, y1)-(x2, y2)`
/// (either endpoint order) within [tolerance] pixels.
bool _matchesSegment(
  DetectedSegment actual,
  double x1,
  double y1,
  double x2,
  double y2,
  double tolerance,
) {
  bool close(double a, double b) => (a - b).abs() <= tolerance;
  final forward =
      close(actual.p1.x, x1) &&
      close(actual.p1.y, y1) &&
      close(actual.p2.x, x2) &&
      close(actual.p2.y, y2);
  final reverse =
      close(actual.p1.x, x2) &&
      close(actual.p1.y, y2) &&
      close(actual.p2.x, x1) &&
      close(actual.p2.y, y1);
  return forward || reverse;
}

void main() {
  const tol = 5.0;

  group('Synthetic line extraction', () {
    test('extracts H and V lines of a rectangular loop within 5 px', () {
      final png = _renderSyntheticPng(800, 600, (c) {
        final black = cv.Scalar(0, 0, 0, 0);
        // Top and bottom horizontal wires
        cv.line(c, cv.Point(100, 120), cv.Point(700, 120), black, thickness: 4);
        cv.line(c, cv.Point(100, 480), cv.Point(700, 480), black, thickness: 4);
        // Left and right vertical wires
        cv.line(c, cv.Point(100, 120), cv.Point(100, 480), black, thickness: 4);
        cv.line(c, cv.Point(700, 120), cv.Point(700, 480), black, thickness: 4);
      });

      final res = extractLinesSyncForTest(png);
      expect(res.width, 800);
      expect(res.height, 600);
      expect(res.workWidth, 800);
      expect(res.workHeight, 600);
      expect(res.segments, hasLength(4));

      final expected = const [
        (100.0, 120.0, 700.0, 120.0),
        (100.0, 480.0, 700.0, 480.0),
        (100.0, 120.0, 100.0, 480.0),
        (700.0, 120.0, 700.0, 480.0),
      ];
      for (final (x1, y1, x2, y2) in expected) {
        expect(
          res.segments.any((s) => _matchesSegment(s, x1, y1, x2, y2, tol)),
          isTrue,
          reason:
              'Expected segment ($x1,$y1)-($x2,$y2) not found in ${res.segments}',
        );
      }
    });

    test('crossing (+) yields two continuous H and V segments', () {
      final png = _renderSyntheticPng(600, 600, (c) {
        final black = cv.Scalar(0, 0, 0, 0);
        cv.line(c, cv.Point(100, 300), cv.Point(500, 300), black, thickness: 4);
        cv.line(c, cv.Point(300, 100), cv.Point(300, 500), black, thickness: 4);
      });

      final res = extractLinesSyncForTest(png);
      expect(res.segments, hasLength(2));
      expect(
        res.segments.any((s) => _matchesSegment(s, 100, 300, 500, 300, tol)),
        isTrue,
        reason: 'Missing horizontal crossing line in ${res.segments}',
      );
      expect(
        res.segments.any((s) => _matchesSegment(s, 300, 100, 300, 500, tol)),
        isTrue,
        reason: 'Missing vertical crossing line in ${res.segments}',
      );
    });

    test('filters isolated dust speckles while preserving circuit lines', () {
      final rng = math.Random(42);
      final png = _renderSyntheticPng(800, 600, (c) {
        final black = cv.Scalar(0, 0, 0, 0);
        cv.line(c, cv.Point(120, 200), cv.Point(680, 200), black, thickness: 4);
        cv.line(c, cv.Point(400, 120), cv.Point(400, 500), black, thickness: 4);
        // Scatter 120 small speckles (1x1 to 3x3).
        for (var i = 0; i < 120; i++) {
          final x = rng.nextInt(790);
          final y = rng.nextInt(590);
          final sz = 1 + rng.nextInt(3);
          cv.rectangle(c, cv.Rect(x, y, sz, sz), black, thickness: -1);
        }
      });

      final res = extractLinesSyncForTest(png);
      expect(res.segments, hasLength(2));
      expect(
        res.segments.any((s) => _matchesSegment(s, 120, 200, 680, 200, tol)),
        isTrue,
      );
      expect(
        res.segments.any((s) => _matchesSegment(s, 400, 120, 400, 500, tol)),
        isTrue,
      );
    });

    test(
      'downscales images above 1600 px while returning cropped-pixel coords',
      () {
        final png = _renderSyntheticPng(2400, 1800, (c) {
          final black = cv.Scalar(0, 0, 0, 0);
          cv.line(
            c,
            cv.Point(300, 450),
            cv.Point(2100, 450),
            black,
            thickness: 8,
          );
          cv.line(
            c,
            cv.Point(1200, 300),
            cv.Point(1200, 1500),
            black,
            thickness: 8,
          );
        });

        final res = extractLinesSyncForTest(png);
        expect(res.width, 2400);
        expect(res.height, 1800);
        expect(
          math.max(res.workWidth, res.workHeight),
          lessThanOrEqualTo(1600),
        );
        expect(res.segments, hasLength(2));
        expect(
          res.segments.any((s) => _matchesSegment(s, 300, 450, 2100, 450, tol)),
          isTrue,
          reason: 'Scaled horizontal line mismatch: ${res.segments}',
        );
        expect(
          res.segments.any(
            (s) => _matchesSegment(s, 1200, 300, 1200, 1500, tol),
          ),
          isTrue,
          reason: 'Scaled vertical line mismatch: ${res.segments}',
        );
      },
    );

    test(
      'applies 90° CW rotation then crop, returning cropped-image pixels',
      () {
        // Original: 800x600. Horizontal line at y=150, x=200..600.
        // After 90° CW rotation: 600x800. Vertical line at x=449, y=200..600.
        // After crop (left=0.5, top=0.0, right=1.0, bottom=1.0): 300x800.
        // Line in cropped coordinates: x = 449 - 300 = 149, y = 200..600.
        final png = _renderSyntheticPng(800, 600, (c) {
          cv.line(
            c,
            cv.Point(200, 150),
            cv.Point(600, 150),
            cv.Scalar(0, 0, 0, 0),
            thickness: 4,
          );
        });

        final res = extractLinesSyncForTest(
          png,
          quarterTurns: 1,
          cropRect: const NormalizedCropRect(
            left: 0.5,
            top: 0.0,
            right: 1.0,
            bottom: 1.0,
          ),
        );
        expect(res.width, 300);
        expect(res.height, 800);
        expect(res.segments, hasLength(1));
        expect(
          _matchesSegment(res.segments.single, 149, 200, 149, 600, tol),
          isTrue,
          reason: 'Unexpected rotated+cropped segment: ${res.segments.single}',
        );
      },
    );

    test('blank image produces no segments', () {
      final png = _renderSyntheticPng(400, 300, (_) {});
      final res = extractLinesSyncForTest(png);
      expect(res.segments, isEmpty);
    });

    test('repeated runs release all native Mats without crashing', () {
      final png = _renderSyntheticPng(640, 480, (c) {
        final black = cv.Scalar(0, 0, 0, 0);
        cv.line(c, cv.Point(80, 120), cv.Point(560, 120), black, thickness: 3);
        cv.line(c, cv.Point(80, 120), cv.Point(80, 360), black, thickness: 3);
      });
      for (var i = 0; i < 10; i++) {
        final res = extractLinesSyncForTest(png);
        expect(res.segments, hasLength(2));
      }
    });

    test('debug masks returned only when includeDebugMasks is true', () {
      final png = _renderSyntheticPng(640, 480, (c) {
        final black = cv.Scalar(0, 0, 0, 0);
        cv.line(c, cv.Point(80, 120), cv.Point(560, 120), black, thickness: 3);
        cv.line(c, cv.Point(80, 120), cv.Point(80, 360), black, thickness: 3);
      });

      final withoutMasks = extractLinesSyncForTest(png);
      expect(withoutMasks.binaryMaskPng, isNull);
      expect(withoutMasks.morphMaskPng, isNull);

      final withMasks = extractLinesSyncForTest(
        png,
        config: const LineExtractionConfig.realPhoto(),
        includeDebugMasks: true,
      );
      expect(withMasks.binaryMaskPng, isNotNull);
      expect(withMasks.morphMaskPng, isNotNull);

      final binMat = cv.imdecode(withMasks.binaryMaskPng!, cv.IMREAD_GRAYSCALE);
      final morphMat = cv.imdecode(
        withMasks.morphMaskPng!,
        cv.IMREAD_GRAYSCALE,
      );
      try {
        expect(binMat.cols, withMasks.workWidth);
        expect(binMat.rows, withMasks.workHeight);
        expect(morphMat.cols, withMasks.workWidth);
        expect(morphMat.rows, withMasks.workHeight);
      } finally {
        morphMat.dispose();
        binMat.dispose();
      }
    });

    test('realPhoto preset handles uneven shadow and short broken wire stubs', () {
      final png = _renderSyntheticPng(800, 600, (c) {
        // Apply horizontal illumination gradient from bright (245) to shadowed (135).
        for (var x = 0; x < 800; x++) {
          final v = (245 - (x / 799.0) * 110).round();
          cv.line(
            c,
            cv.Point(x, 0),
            cv.Point(x, 599),
            cv.Scalar(v.toDouble(), v.toDouble(), v.toDouble(), 0),
            thickness: 1,
          );
        }
        final ink = cv.Scalar(40, 40, 40, 0);
        // Slightly broken horizontal wire across the shadow gradient (3px gap).
        cv.line(c, cv.Point(100, 200), cv.Point(398, 200), ink, thickness: 3);
        cv.line(c, cv.Point(402, 200), cv.Point(700, 200), ink, thickness: 3);
        // Short vertical wire stub (36 px) that default 0.045 ratio drops at 800px.
        cv.line(c, cv.Point(100, 200), cv.Point(100, 236), ink, thickness: 3);
      });

      final res = extractLinesSyncForTest(
        png,
        config: const LineExtractionConfig.realPhoto(),
      );
      expect(
        res.segments.any((s) => _matchesSegment(s, 100, 200, 700, 200, 8.0)),
        isTrue,
        reason:
            'Expected bridged horizontal line across shadow in ${res.segments}',
      );
      expect(
        res.segments.any(
          (s) =>
              (s.p1.x - s.p2.x).abs() < 4.0 && (s.p1.y - s.p2.y).abs() >= 25.0,
        ),
        isTrue,
        reason: 'Expected short vertical stub to survive in ${res.segments}',
      );
    });

    test(
      'prepareModelInput produces [1,3,640,640] NCHW BGR 0..255 top-left pad 114',
      () {
        // Create 800x400 image with known solid BGR color (B=20, G=120, R=240).
        // After top-left letterbox to 640x640: scale=0.8, content occupies 640x320.
        final png = _renderSyntheticPng(800, 400, (c) {
          c.setTo(cv.Scalar(20, 120, 240, 0));
        });

        final input = prepareModelInputSyncForTest(png, inputSize: 640);
        expect(input.srcWidth, 800);
        expect(input.srcHeight, 400);
        expect(input.inputSize, 640);
        expect(input.scale, closeTo(0.8, 1e-6));
        expect(input.tensor.length, 3 * 640 * 640);
        expect(input.uprightPngBytes, isNotEmpty);

        const hw = 640 * 640;
        // Top-left content pixel (x=10, y=10) -> B=20, G=120, R=240
        const topLeftIdx = 10 * 640 + 10;
        expect(input.tensor[topLeftIdx], closeTo(20.0, 1.0));
        expect(input.tensor[hw + topLeftIdx], closeTo(120.0, 1.0));
        expect(input.tensor[2 * hw + topLeftIdx], closeTo(240.0, 1.0));

        // Bottom content row (x=639, y=319) -> still BGR (20, 120, 240)
        const botContentIdx = 319 * 640 + 639;
        expect(input.tensor[botContentIdx], closeTo(20.0, 1.0));
        expect(input.tensor[hw + botContentIdx], closeTo(120.0, 1.0));
        expect(input.tensor[2 * hw + botContentIdx], closeTo(240.0, 1.0));

        // Bottom padding region (x=10, y=325) -> exact 114.0 on all 3 channels
        const padIdx = 325 * 640 + 10;
        expect(input.tensor[padIdx], closeTo(114.0, 0.01));
        expect(input.tensor[hw + padIdx], closeTo(114.0, 0.01));
        expect(input.tensor[2 * hw + padIdx], closeTo(114.0, 0.01));
      },
    );

    test(
      'prepareModelInput matches rotation and crop dimensions',
      () {
        // 800x600 -> 90° CW -> 600x800 -> right half crop -> 300x800
        // Letterbox to 640: scale = 640/800 = 0.8 -> content is 240x640, right pad is 114.
        final png = _renderSyntheticPng(800, 600, (c) {
          c.setTo(cv.Scalar(10, 50, 200, 0));
        });
        final input = prepareModelInputSyncForTest(
          png,
          quarterTurns: 1,
          cropRect: const NormalizedCropRect(
            left: 0.5,
            top: 0.0,
            right: 1.0,
            bottom: 1.0,
          ),
          inputSize: 640,
        );
        expect(input.srcWidth, 300);
        expect(input.srcHeight, 800);
        expect(input.scale, closeTo(0.8, 1e-6));
        const hw = 640 * 640;
        expect(input.tensor[10 * 640 + 10], closeTo(10.0, 1.0)); // content B
        expect(input.tensor[10 * 640 + 250], closeTo(114.0, 0.01)); // right pad
        expect(input.tensor[hw + 10 * 640 + 250], closeTo(114.0, 0.01));
      },
    );

    test(
      'excludeBoxes erases strokes inside masked region while keeping adjacent wires',
      () {
        final png = _renderSyntheticPng(800, 600, (c) {
          final black = cv.Scalar(0, 0, 0, 0);
          // Continuous horizontal wire from x=100 to x=700 at y=300.
          cv.line(
            c,
            cv.Point(100, 300),
            cv.Point(700, 300),
            black,
            thickness: 4,
          );
          // Extra horizontal stroke inside masked box (x=320..480, y=280..320)
          cv.rectangle(c, cv.Rect(330, 270, 140, 60), black, thickness: 3);
        });

        final masked = extractLinesSyncForTest(
          png,
          excludeBoxes: [PixelBox(320, 260, 480, 340)],
        );
        // Must split into two adjacent horizontal wire segments: [100..320] and [480..700].
        expect(masked.segments, hasLength(2));
        expect(
          masked.segments.any((s) => _matchesSegment(s, 100, 300, 320, 300, 6)),
          isTrue,
          reason: 'Expected left wire preserved up to mask edge: ${masked.segments}',
        );
        expect(
          masked.segments.any((s) => _matchesSegment(s, 480, 300, 700, 300, 6)),
          isTrue,
          reason: 'Expected right wire preserved from mask edge: ${masked.segments}',
        );
      },
    );
  });
}
