import 'dart:convert';
import 'dart:typed_data';

import 'package:circuit_app/screens/vision_line_scan_screen.dart';
import 'package:circuit_app/screens/vision_review_screen.dart';
import 'package:circuit_app/services/vision_line_extractor.dart';
import 'package:circuit_app/vision/circuit_detector.dart';
import 'package:circuit_app/vision/yolox_circuit_decoder.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:circuit_vision/circuit_vision.dart';
import 'package:circuit_vision_native/circuit_vision_native.dart'
    show LetterboxInput;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Valid 1x1 transparent PNG.
final Uint8List _kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _FakePicker implements VisionImagePicker {
  @override
  Future<PickedVisionImage?> pick(VisionImagePickSource source) async {
    return PickedVisionImage(name: 'sketch.png', bytes: _kTinyPng);
  }
}

class _FakeModelExtractor
    implements VisionLineExtractor, ModelInputVisionLineExtractor {
  List<PixelBox>? lastExcludeBoxes;

  @override
  Future<VisionPreviewImage> preparePreview(Uint8List imageBytes) async {
    return VisionPreviewImage(
      previewBytes: _kTinyPng,
      fullWidth: 400,
      fullHeight: 400,
      previewWidth: 400,
      previewHeight: 400,
      exifOrientation: 1,
      decodeMs: 4,
    );
  }

  @override
  Future<LetterboxInput> prepareModelInput(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
    int inputSize = 640,
  }) async {
    return LetterboxInput(
      tensor: Float32List(3 * inputSize * inputSize),
      scale: 1.6,
      srcWidth: 400,
      srcHeight: 400,
      inputSize: inputSize,
      uprightPngBytes: _kTinyPng,
    );
  }

  @override
  Future<VisionLineOutput> extractLinesMasked(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
    List<PixelBox> excludeBoxes = const [],
    bool includeDebugMasks = true,
    VisionLineTuning tuning = VisionLineTuning.defaults,
  }) async {
    lastExcludeBoxes = excludeBoxes;
    return VisionLineOutput(
      width: 400,
      height: 400,
      workWidth: 400,
      workHeight: 400,
      exifOrientation: 1,
      segments: [
        DetectedSegment(p1: PixelPoint(100, 100), p2: PixelPoint(170, 100), score: 1.0),
        DetectedSegment(p1: PixelPoint(100, 100), p2: PixelPoint(100, 175), score: 1.0),
        DetectedSegment(p1: PixelPoint(230, 100), p2: PixelPoint(300, 100), score: 1.0),
        DetectedSegment(p1: PixelPoint(300, 100), p2: PixelPoint(300, 300), score: 1.0),
        DetectedSegment(p1: PixelPoint(100, 225), p2: PixelPoint(100, 310), score: 1.0),
        DetectedSegment(p1: PixelPoint(100, 300), p2: PixelPoint(300, 300), score: 1.0),
      ],
      overlayImageBytes: _kTinyPng,
      binaryMaskPng: _kTinyPng,
      morphMaskPng: _kTinyPng,
      timings: const VisionLineTimings(
        decodeMs: 2,
        rotateCropMs: 1,
        downscaleMs: 1,
        thresholdMorphMs: 3,
        extractSegmentsMs: 2,
        totalMs: 9,
      ),
    );
  }

  @override
  Future<VisionLineOutput> extractLines(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
  }) => extractLinesMasked(
    imageBytes,
    cropRect: cropRect,
    quarterTurns: quarterTurns,
  );
}

class _FakeCircuitDetector implements CircuitDetector {
  _FakeCircuitDetector({this.shouldFail = false});

  final bool shouldFail;

  @override
  Future<DetectionRunResult> detect(
    LetterboxInput input, {
    double confThreshold = YoloxCircuitDecoder.defaultConfThreshold,
  }) async {
    if (shouldFail) {
      throw const CircuitDetectorException(
        stage: 'session_init',
        cause: 'Simulated ORT load error',
      );
    }
    final rows = List<double>.filled(3 * YoloxCircuitDecoder.rowStride, 0.0);
    void put(int i, double cx, double cy, double w, double h, int cid) {
      final b = i * YoloxCircuitDecoder.rowStride;
      rows[b] = cx;
      rows[b + 1] = cy;
      rows[b + 2] = w;
      rows[b + 3] = h;
      rows[b + 4] = 0.95;
      rows[b + 5 + cid] = 0.95;
    }

    put(0, 160, 320, 80, 80, 2); // vsrc_up
    put(1, 320, 160, 96, 48, 0); // resistor_h
    put(2, 160, 512, 64, 32, 18); // ground
    final decoded = YoloxCircuitDecoder.decode(
      rows,
      scale: input.scale,
      srcWidth: input.srcWidth,
      srcHeight: input.srcHeight,
      confThreshold: confThreshold,
    );
    return DetectionRunResult(decoded: decoded, onnxMs: 18, decodeMs: 2);
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets(
    'Full mocked V2b -> V2c -> VisionReviewScreen (V2a) -> Schematic flow on 360x740',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final extractor = _FakeModelExtractor();
      final detector = _FakeCircuitDetector();
      Schematic? returnedSchematic;

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    key: const Key('launch_scan'),
                    onPressed: () async {
                      returnedSchematic = await Navigator.of(context)
                          .push<Schematic>(
                            MaterialPageRoute(
                              builder: (_) => VisionLineScanScreen(
                                extractor: extractor,
                                imagePicker: _FakePicker(),
                                detector: detector,
                                isAndroidOverride: true,
                              ),
                            ),
                          );
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('launch_scan')));
      await tester.pumpAndSettle();

      // Pick photo from gallery.
      await tester.tap(find.byKey(const Key('vision_pick_gallery_button')));
      await tester.pumpAndSettle();

      // Run V2c detect + masked wire extraction.
      await tester.tap(find.byKey(const Key('vision_extract_lines_button')));
      await tester.pumpAndSettle();

      // Confirm excludeBoxes were passed from detector into masked wire extraction!
      expect(extractor.lastExcludeBoxes, isNotNull);
      expect(extractor.lastExcludeBoxes!.length, 3);
      expect(find.byKey(const Key('vision_open_review_button')), findsOneWidget);
      expect(find.byKey(const Key('vision_detection_overlay_paint')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Navigate into VisionReviewScreen (V2a).
      await tester.tap(find.byKey(const Key('vision_open_review_button')));
      await tester.pumpAndSettle();
      expect(find.byType(VisionReviewScreen), findsOneWidget);

      // Apply button should exist (returning a Schematic if tapped, or verifying V2a loaded).
      expect(find.text('اعمال به مدار'), findsOneWidget);
      // Confirm no layout overflow exceptions at 360x740.
      expect(tester.takeException(), isNull);

      // Trigger pop with schematic directly if values are unset (apply guard checks values),
      // and verify VisionLineScanScreen forwards the returned Schematic back cleanly.
      final reviewCtx = tester.element(find.byType(VisionReviewScreen));
      final sampleSchematic = Schematic(
        version: 2,
        parts: [
          SchematicPart(
            id: 'V1',
            type: PartType.v,
            pins: const [GridPoint(0, 0), GridPoint(0, 2)],
            value: 5.0,
          ),
          SchematicPart(
            id: 'R1',
            type: PartType.r,
            pins: const [GridPoint(0, 0), GridPoint(2, 0)],
            value: 10.0,
          ),
          SchematicPart(
            id: 'GND1',
            type: PartType.gnd,
            pins: const [GridPoint(0, 2)],
          ),
        ],
        wires: const [
          [GridPoint(2, 0), GridPoint(2, 2), GridPoint(0, 2)],
        ],
      );
      Navigator.of(reviewCtx).pop<Schematic>(sampleSchematic);
      await tester.pumpAndSettle();

      expect(returnedSchematic, isNotNull);
      expect(returnedSchematic!.parts.length, 3);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Detector failure falls back gracefully to V2b line-only preview with Persian warning',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: VisionLineScanScreen(
              extractor: _FakeModelExtractor(),
              imagePicker: _FakePicker(),
              detector: _FakeCircuitDetector(shouldFail: true),
              isAndroidOverride: false,
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('vision_pick_file_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('vision_extract_lines_button')));
      await tester.pumpAndSettle();

      expect(find.text('هشدار تشخیص خودکار'), findsOneWidget);
      expect(find.text('جزئیات فنی خطا'), findsOneWidget);
      expect(find.byKey(const Key('vision_open_review_button')), findsNothing);
      expect(find.byKey(const Key('vision_segment_overlay_paint')), findsOneWidget);

      // Expand technical error details and confirm staged error + copy button fit on 360x740.
      await tester.tap(find.byKey(const Key('vision_detector_error_toggle')));
      await tester.pumpAndSettle();
      expect(find.textContaining('[session_init]'), findsOneWidget);
      expect(
        find.byKey(const Key('vision_copy_detector_error_button')),
        findsOneWidget,
      );
      expect(
        find.text('تشخیص خودکار اجزا انجام نشد و حالت فقط خطوط سیم (V2b) فعال شد.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
