import 'dart:io';
import 'dart:typed_data';

import 'package:circuit_app/vision/circuit_detector.dart';
import 'package:circuit_app/vision/onnx_circuit_detector.dart';
import 'package:circuit_app/vision/vision_model_manifest.dart';
import 'package:circuit_app/vision/yolox_circuit_decoder.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:circuit_vision/circuit_vision.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';

/// Builds a flat `[1, N, 27]` buffer where each tuple adds one row:
/// `(cx, cy, w, h, obj, classId, classScore)`.
List<double> _buildFlatOutput(
  List<(double, double, double, double, double, int, double)> rows,
) {
  final out = List<double>.filled(
    rows.length * YoloxCircuitDecoder.rowStride,
    0.0,
  );
  for (var i = 0; i < rows.length; i++) {
    final (cx, cy, w, h, obj, cid, clsScore) = rows[i];
    final base = i * YoloxCircuitDecoder.rowStride;
    out[base] = cx;
    out[base + 1] = cy;
    out[base + 2] = w;
    out[base + 3] = h;
    out[base + 4] = obj;
    out[base + 5 + cid] = clsScore;
  }
  return out;
}

void main() {
  group('VisionModelManifest', () {
    test('bundled v1 manifest and ONNX bytes pass full SHA-256 validation', () {
      final manifestFile = File(
        'assets/models/yolox_nano_circuit22_v1.manifest.json',
      );
      final modelFile = File('assets/models/yolox_nano_circuit22_v1.onnx');
      expect(manifestFile.existsSync(), isTrue);
      expect(modelFile.existsSync(), isTrue);

      final manifest = VisionModelManifest.parseAndValidate(
        manifestFile.readAsStringSync(),
      );
      expect(manifest.version, 1);
      expect(manifest.inputSize, 640);
      expect(manifest.classes, kVisionClassesV1);
      expect(manifest.sha256Hex,
          '770597a8cf6b34857b649c96376175ccd5f6b64f55eea3c9733d69ceb246aa8d');
      expect(
        () => manifest.verifyModelBytes(modelFile.readAsBytesSync()),
        returnsNormally,
      );
    });

    test('rejects tampered version, S, class order, or SHA-256 bytes', () {
      final raw = File(
        'assets/models/yolox_nano_circuit22_v1.manifest.json',
      ).readAsStringSync();

      expect(
        () => VisionModelManifest.parseAndValidate(
          raw.replaceFirst('"version": 1', '"version": 2'),
        ),
        throwsFormatException,
      );
      expect(
        () => VisionModelManifest.parseAndValidate(
          raw.replaceFirst('"S": 640', '"S": 416'),
        ),
        throwsFormatException,
      );
      expect(
        () => VisionModelManifest.parseAndValidate(
          raw.replaceFirst('"vsrc_up"', '"vsrc_down"'),
        ),
        throwsFormatException,
      );

      final manifest = VisionModelManifest.parseAndValidate(raw);
      expect(
        () => manifest.verifyModelBytes(Uint8List.fromList([1, 2, 3, 4])),
        throwsStateError,
      );
    });
  });

  group('YoloxCircuitDecoder', () {
    test('maps all 22 classes with exact pin conventions', () {
      // Non-overlapping boxes spaced vertically on an 800x800 canvas (scale=0.8).
      final rows = <(double, double, double, double, double, int, double)>[
        for (var cid = 0; cid < 22; cid++)
          (100.0 + (cid % 4) * 140.0, 80.0 + (cid ~/ 4) * 90.0, 48.0, 48.0, 0.9, cid, 0.9),
      ];
      final decoded = YoloxCircuitDecoder.decode(
        _buildFlatOutput(rows),
        scale: 0.8,
        srcWidth: 800,
        srcHeight: 800,
      );

      expect(decoded.detections, hasLength(22));
      expect(decoded.components, hasLength(20)); // 0..18 + 21
      expect(decoded.junctions, hasLength(1)); // 19
      expect(decoded.texts, hasLength(1)); // 20

      // Helper to find the component decoded from a specific class ID.
      DetectedComponent byCid(int cid) {
        final raw = decoded.detections.firstWhere((d) => d.classId == cid);
        return decoded.components.firstWhere((c) => c.box == raw.box);
      }

      // Check resistors.
      final rh = byCid(0);
      expect(rh.kind, DetectedComponentKind.resistor);
      expect(rh.pins[0].x, lessThan(rh.pins[1].x)); // [left, right]
      final rv = byCid(1);
      expect(rv.kind, DetectedComponentKind.resistor);
      expect(rv.pins[0].y, lessThan(rv.pins[1].y)); // [top, bottom]

      // Check vsrc [plus, minus] in all 4 directions.
      expect(byCid(2).pins[0].y, lessThan(byCid(2).pins[1].y)); // vsrc_up: top, bot
      expect(byCid(3).pins[0].x, greaterThan(byCid(3).pins[1].x)); // vsrc_right: right, left
      expect(byCid(4).pins[0].y, greaterThan(byCid(4).pins[1].y)); // vsrc_down: bot, top
      expect(byCid(5).pins[0].x, lessThan(byCid(5).pins[1].x)); // vsrc_left: left, right

      // Check isrc [tail, head] in all 4 directions (arrow points to head!).
      expect(byCid(6).pins[0].y, greaterThan(byCid(6).pins[1].y)); // isrc_up: bot, top
      expect(byCid(7).pins[0].x, lessThan(byCid(7).pins[1].x)); // isrc_right: left, right
      expect(byCid(8).pins[0].y, lessThan(byCid(8).pins[1].y)); // isrc_down: top, bot
      expect(byCid(9).pins[0].x, greaterThan(byCid(9).pins[1].x)); // isrc_left: right, left

      // Check dvsrc [plus, minus] & disrc [tail, head].
      expect(byCid(10).pins[0].y, lessThan(byCid(10).pins[1].y)); // dvsrc_up
      expect(byCid(11).pins[0].x, greaterThan(byCid(11).pins[1].x)); // dvsrc_right
      expect(byCid(12).pins[0].y, greaterThan(byCid(12).pins[1].y)); // dvsrc_down
      expect(byCid(13).pins[0].x, lessThan(byCid(13).pins[1].x)); // dvsrc_left
      expect(byCid(14).pins[0].y, greaterThan(byCid(14).pins[1].y)); // disrc_up
      expect(byCid(15).pins[0].x, lessThan(byCid(15).pins[1].x)); // disrc_right
      expect(byCid(16).pins[0].y, lessThan(byCid(16).pins[1].y)); // disrc_down
      expect(byCid(17).pins[0].x, greaterThan(byCid(17).pins[1].x)); // disrc_left

      // Ground: strictly 1 pin at top midpoint.
      final gnd = byCid(18);
      expect(gnd.kind, DetectedComponentKind.ground);
      expect(gnd.pins, hasLength(1));
      expect(gnd.pins.single.y, closeTo(gnd.box.top, 1e-6));
      expect(gnd.pins.single.x, closeTo(gnd.box.centerX, 1e-6));

      // Unsupported: 0 pins.
      final unsup = byCid(21);
      expect(unsup.kind, DetectedComponentKind.unsupported);
      expect(unsup.pins, isEmpty);

      // excludeBoxes MUST include 20 components + 1 text, and NEVER junction!
      expect(decoded.excludeBoxes, hasLength(21));
      final jPt = decoded.junctions.single.point;
      for (final eb in decoded.excludeBoxes) {
        final insideJunction = jPt.x >= eb.left &&
            jPt.x <= eb.right &&
            jPt.y >= eb.top &&
            jPt.y <= eb.bottom;
        expect(insideJunction, isFalse, reason: 'Junction must not be masked!');
      }
    });

    test('applies component NMS across {0..18,21} keeping junction/text independent', () {
      final rows = <(double, double, double, double, double, int, double)>[
        // Overlapping resistor_h (score 0.81) and unsupported (score 0.49) -> keep resistor_h!
        (200, 200, 60, 40, 0.9, 0, 0.9),
        (202, 200, 58, 40, 0.7, 21, 0.7),
        // Overlapping junction & text at the same spot -> both MUST survive!
        (200, 200, 20, 20, 0.8, 19, 0.8),
        (200, 200, 30, 20, 0.8, 20, 0.8),
        // Below conf=0.25 -> dropped!
        (400, 400, 40, 40, 0.4, 1, 0.5), // 0.20 < 0.25
      ];
      final decoded = YoloxCircuitDecoder.decode(
        _buildFlatOutput(rows),
        scale: 1.0,
        srcWidth: 640,
        srcHeight: 640,
      );
      expect(decoded.suppressedByComponentNms, 1);
      expect(decoded.components, hasLength(1));
      expect(decoded.components.single.kind, DetectedComponentKind.resistor);
      expect(decoded.junctions, hasLength(1));
      expect(decoded.texts, hasLength(1));
    });

    test('un-letterboxes non-square coords and clamps to image bounds', () {
      // Source 800x400 -> scale = 0.8. Center (320, 160), size (80, 40) -> box [350..450, 175..225].
      // Second box extends past top-left edge -> clamped to 0.
      final rows = <(double, double, double, double, double, int, double)>[
        (320, 160, 80, 40, 0.9, 0, 0.9),
        (10, 10, 60, 60, 0.9, 18, 0.9),
      ];
      final decoded = YoloxCircuitDecoder.decode(
        _buildFlatOutput(rows),
        scale: 0.8,
        srcWidth: 800,
        srcHeight: 400,
      );
      final r = decoded.components.firstWhere(
        (c) => c.kind == DetectedComponentKind.resistor,
      );
      expect(r.box.left, closeTo(350.0, 1e-4));
      expect(r.box.top, closeTo(175.0, 1e-4));
      expect(r.box.right, closeTo(450.0, 1e-4));
      expect(r.box.bottom, closeTo(225.0, 1e-4));

      final g = decoded.components.firstWhere(
        (c) => c.kind == DetectedComponentKind.ground,
      );
      expect(g.box.left, 0.0);
      expect(g.box.top, 0.0);
      expect(g.box.right, closeTo(50.0, 1e-4));
      expect(g.box.bottom, closeTo(50.0, 1e-4));
    });

    test('round-trips cleanly into buildSchematic(visionInput) with zero errors', () {
      // Simple closed loop: vsrc_up on left, resistor_h on top, ground at bottom-left.
      // Source 400x400, scale = 1.6.
      final rows = <(double, double, double, double, double, int, double)>[
        (160, 320, 80, 80, 0.95, 2, 0.95), // vsrc_up -> x=75..125, y=175..225
        (320, 160, 96, 48, 0.95, 0, 0.95), // resistor_h -> x=170..230, y=85..115
        (160, 512, 64, 32, 0.95, 18, 0.95), // ground -> x=80..120, y=310..330
      ];
      final decoded = YoloxCircuitDecoder.decode(
        _buildFlatOutput(rows),
        scale: 1.6,
        srcWidth: 400,
        srcHeight: 400,
      );
      final vi = decoded.toVisionInput(
        width: 400,
        height: 400,
        segments: [
          DetectedSegment(p1: PixelPoint(100, 100), p2: PixelPoint(170, 100), score: 1.0),
          DetectedSegment(p1: PixelPoint(100, 100), p2: PixelPoint(100, 175), score: 1.0),
          DetectedSegment(p1: PixelPoint(230, 100), p2: PixelPoint(300, 100), score: 1.0),
          DetectedSegment(p1: PixelPoint(300, 100), p2: PixelPoint(300, 300), score: 1.0),
          DetectedSegment(p1: PixelPoint(100, 225), p2: PixelPoint(100, 310), score: 1.0),
          DetectedSegment(p1: PixelPoint(100, 300), p2: PixelPoint(300, 300), score: 1.0),
        ],
      );
      final res = buildSchematic(vi);
      expect(res.schematic.parts.any((p) => p.type == PartType.v), isTrue);
      expect(res.schematic.parts.any((p) => p.type == PartType.r), isTrue);
      expect(res.schematic.parts.any((p) => p.type == PartType.gnd), isTrue);
    });
  });

  group('OnnxCircuitDetector helpers', () {
    test('flattenOutputToNums handles Float32List, Float64List, List<num>, and nested dynamic lists', () {
      final f32 = Float32List.fromList([1.5, 2.5, 3.5]);
      expect(OnnxCircuitDetector.flattenOutputToNums(f32), [1.5, 2.5, 3.5]);

      final f64 = Float64List.fromList([4.25, 5.75]);
      expect(OnnxCircuitDetector.flattenOutputToNums(f64), [4.25, 5.75]);

      final mixed = <num>[1, 2.5, 3];
      expect(OnnxCircuitDetector.flattenOutputToNums(mixed), [1, 2.5, 3]);

      final nested = <dynamic>[
        [
          <dynamic>[1.0, 2],
          <dynamic>[3.5, 4],
        ],
      ];
      expect(
        OnnxCircuitDetector.flattenOutputToNums(nested),
        [1.0, 2, 3.5, 4],
      );

      expect(
        () => OnnxCircuitDetector.flattenOutputToNums(const ['bad']),
        throwsFormatException,
      );
      expect(
        () => OnnxCircuitDetector.flattenOutputToNums(null),
        throwsFormatException,
      );
    });

    test('CircuitDetectorException preserves stage and formats PlatformException details', () {
      final err = CircuitDetectorException(
        stage: 'session_init',
        cause: PlatformException(
          code: 'ORT_ERROR',
          message: 'Failed to load model',
          details: 'First line stack\nSecond line stack',
        ),
        detail: 'modelPath=/tmp/model.onnx',
      );
      final text = err.technicalSummary;
      expect(text, contains('[session_init]'));
      expect(text, contains('PlatformException(ORT_ERROR)'));
      expect(text, contains('Failed to load model'));
      expect(text, contains('First line stack'));
      expect(text, contains('modelPath=/tmp/model.onnx'));
      expect(text, isNot(contains('Second line stack')));
    });
  });
}
