import 'dart:convert';
import 'dart:typed_data';

import 'package:circuit_app/screens/vision_line_scan_screen.dart';
import 'package:circuit_app/services/vision_line_extractor.dart';
import 'package:circuit_app/utils/typography.dart';
import 'package:circuit_app/widgets/vision_crop_editor.dart';
import 'package:circuit_vision/circuit_vision.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Valid 1x1 transparent PNG so Flutter's Image.memory decodes cleanly in tests.
final Uint8List _kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _FakeImagePicker implements VisionImagePicker {
  _FakeImagePicker({this.nextImage});

  PickedVisionImage? nextImage;
  VisionImagePickSource? lastSource;

  @override
  Future<PickedVisionImage?> pick(VisionImagePickSource source) async {
    lastSource = source;
    return nextImage;
  }
}

class _FakeLineExtractor implements VisionLineExtractor {
  _FakeLineExtractor({this.previewError, this.segments = const []});

  Object? previewError;
  List<DetectedSegment> segments;

  VisionCropRect? lastCropRect;
  int? lastQuarterTurns;

  @override
  Future<VisionPreviewImage> preparePreview(Uint8List imageBytes) async {
    if (previewError != null) throw previewError!;
    return VisionPreviewImage(
      previewBytes: _kTinyPng,
      fullWidth: 1200,
      fullHeight: 800,
      previewWidth: 1200,
      previewHeight: 800,
      exifOrientation: 6,
      decodeMs: 12,
    );
  }

  @override
  Future<VisionLineOutput> extractLines(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
  }) async {
    lastCropRect = cropRect;
    lastQuarterTurns = quarterTurns;
    return VisionLineOutput(
      width: 600,
      height: 800,
      workWidth: 600,
      workHeight: 800,
      exifOrientation: 6,
      segments: segments,
      overlayImageBytes: _kTinyPng,
      timings: const VisionLineTimings(
        decodeMs: 10,
        rotateCropMs: 3,
        downscaleMs: 2,
        thresholdMorphMs: 15,
        extractSegmentsMs: 4,
        totalMs: 34,
      ),
    );
  }
}

Widget _wrapApp(Widget child) {
  return MaterialApp(
    theme: ThemeData(useMaterial3: true, fontFamily: kPersianFontFamily),
    builder: (context, inner) => Directionality(
      textDirection: TextDirection.rtl,
      child: inner ?? const SizedBox.shrink(),
    ),
    home: child,
  );
}

void main() {
  testWidgets('Android shows camera and gallery buttons plus capture hint', (
    tester,
  ) async {
    final picker = _FakeImagePicker();
    final extractor = _FakeLineExtractor();
    await tester.pumpWidget(
      _wrapApp(
        VisionLineScanScreen(
          imagePicker: picker,
          extractor: extractor,
          isAndroidOverride: true,
        ),
      ),
    );

    expect(
      find.text(
        'مستقیم از بالا عکس بگیرید، نور یکنواخت باشد و کل مدار در کادر باشد.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('vision_pick_camera_button')), findsOneWidget);
    expect(find.byKey(const Key('vision_pick_gallery_button')), findsOneWidget);
    expect(find.byKey(const Key('vision_pick_file_button')), findsNothing);
  });

  testWidgets('Windows shows file-only button', (tester) async {
    await tester.pumpWidget(
      _wrapApp(
        VisionLineScanScreen(
          imagePicker: _FakeImagePicker(),
          extractor: _FakeLineExtractor(),
          isAndroidOverride: false,
        ),
      ),
    );

    expect(find.byKey(const Key('vision_pick_file_button')), findsOneWidget);
    expect(find.byKey(const Key('vision_pick_camera_button')), findsNothing);
    expect(find.byKey(const Key('vision_pick_gallery_button')), findsNothing);
  });

  testWidgets(
    'Crop/rotate UI passes quarterTurns and displays segment overlay',
    (tester) async {
      final picker = _FakeImagePicker(
        nextImage: PickedVisionImage(name: 'circuit.jpg', bytes: _kTinyPng),
      );
      final extractor = _FakeLineExtractor(
        segments: [
          DetectedSegment(
            p1: PixelPoint(100, 120),
            p2: PixelPoint(500, 120),
            score: 0.98,
          ),
          DetectedSegment(
            p1: PixelPoint(100, 120),
            p2: PixelPoint(100, 480),
            score: 0.96,
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapApp(
          VisionLineScanScreen(
            imagePicker: picker,
            extractor: extractor,
            isAndroidOverride: false,
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('vision_pick_file_button')));
      await tester.pumpAndSettle();

      // Crop/rotate stage is visible.
      expect(find.byKey(const Key('vision_crop_rotated_box')), findsOneWidget);
      expect(find.byKey(const Key('vision_rotate_90_button')), findsOneWidget);

      // Rotate 90° CW once.
      await tester.tap(find.byKey(const Key('vision_rotate_90_button')));
      await tester.pumpAndSettle();
      final rotatedBox = tester.widget<RotatedBox>(
        find.byKey(const Key('vision_crop_rotated_box')),
      );
      expect(rotatedBox.quarterTurns, 1);

      // Run extraction.
      await tester.tap(find.byKey(const Key('vision_extract_lines_button')));
      await tester.pumpAndSettle();

      expect(extractor.lastQuarterTurns, 1);
      expect(extractor.lastCropRect, VisionCropRect.full);

      // Debug overlay visible with stats and toggleable.
      expect(
        find.byKey(const Key('vision_segment_overlay_paint')),
        findsOneWidget,
      );
      expect(find.textContaining('خطوط استخراج‌شده: 2'), findsOneWidget);
      expect(find.textContaining('افقی: 1، عمودی: 1'), findsOneWidget);

      // Toggle overlay off and back on.
      await tester.tap(find.byKey(const Key('vision_toggle_overlay_switch')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('vision_segment_overlay_paint')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('vision_toggle_overlay_switch')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('vision_segment_overlay_paint')),
        findsOneWidget,
      );
    },
  );

  testWidgets('Bad file displays Persian error banner without crashing', (
    tester,
  ) async {
    final picker = _FakeImagePicker(
      nextImage: PickedVisionImage(
        name: 'not_an_image.gif',
        bytes: Uint8List.fromList([1, 2, 3]),
      ),
    );
    final extractor = _FakeLineExtractor(
      previewError: const VisionLineException(
        'فرمت فایل پشتیبانی نمی‌شود. فقط تصاویر JPEG و PNG مجاز هستند.',
      ),
    );

    await tester.pumpWidget(
      _wrapApp(
        VisionLineScanScreen(
          imagePicker: picker,
          extractor: extractor,
          isAndroidOverride: false,
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('vision_pick_file_button')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'فرمت فایل پشتیبانی نمی‌شود. فقط تصاویر JPEG و PNG مجاز هستند.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Renders cleanly on narrow mobile viewport (360x740)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final picker = _FakeImagePicker(
      nextImage: PickedVisionImage(name: 'narrow.png', bytes: _kTinyPng),
    );
    final extractor = _FakeLineExtractor(
      segments: [
        DetectedSegment(
          p1: PixelPoint(50, 100),
          p2: PixelPoint(400, 100),
          score: 0.99,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrapApp(
        VisionLineScanScreen(
          imagePicker: picker,
          extractor: extractor,
          isAndroidOverride: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('vision_pick_gallery_button')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('vision_extract_lines_button')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '4-way preview toggle (with null-mask fallback) and collapsible live sliders work',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final picker = _FakeImagePicker(
        nextImage: PickedVisionImage(name: 'photo.jpg', bytes: _kTinyPng),
      );
      final debugExtractor = _FakeDebugLineExtractor(
        segments: [
          DetectedSegment(
            p1: PixelPoint(40, 80),
            p2: PixelPoint(320, 80),
            score: 0.95,
          ),
        ],
        includeMasks: false,
      );

      await tester.pumpWidget(
        _wrapApp(
          VisionLineScanScreen(
            imagePicker: picker,
            extractor: debugExtractor,
            isAndroidOverride: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('vision_pick_gallery_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('vision_extract_lines_button')));
      await tester.pumpAndSettle();

      // Default mode is finalLines with segments drawn.
      expect(
        find.byKey(const Key('vision_segment_overlay_paint')),
        findsOneWidget,
      );
      expect(find.textContaining('نسخه V2c'), findsOneWidget);

      // Original mode hides segment overlay.
      await tester.tap(find.byKey(const Key('vision_preview_mode_original')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('vision_segment_overlay_paint')),
        findsNothing,
      );

      // Binary and morphology modes show fallback message when masks are null.
      await tester.tap(find.byKey(const Key('vision_preview_mode_binary')));
      await tester.pumpAndSettle();
      expect(
        find.text('تصویر دیباگ برای این لایه در دسترس نیست.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('vision_preview_mode_morphology')));
      await tester.pumpAndSettle();
      expect(
        find.text('تصویر دیباگ برای این لایه در دسترس نیست.'),
        findsOneWidget,
      );

      // Switch back to finalLines and enable masks on subsequent extractions.
      debugExtractor.includeMasks = true;
      final finalChip = find.byKey(const Key('vision_preview_mode_finalLines'));
      await tester.ensureVisible(finalChip);
      await tester.tap(finalChip);
      await tester.pumpAndSettle();

      // Expand live sliders panel and confirm no overflow at 360x740.
      await tester.tap(find.byKey(const Key('vision_tuning_expansion_tile')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('حساسیت نور'), findsOneWidget);
      expect(find.text('حداقل طول خط'), findsOneWidget);
      expect(find.text('اتصال قطعات شکسته'), findsOneWidget);

      final callsBefore = debugExtractor.debugCallCount;
      await tester.drag(
        find.byKey(const Key('vision_slider_threshold_c')),
        const Offset(60, 0),
      );
      await tester.pumpAndSettle();
      expect(debugExtractor.debugCallCount, greaterThan(callsBefore));
      expect(
        debugExtractor.lastTuning.adaptiveThresholdC,
        isNot(equals(VisionLineTuning.defaults.adaptiveThresholdC)),
      );

      // Now binary mask renders without fallback text.
      await tester.tap(find.byKey(const Key('vision_preview_mode_binary')));
      await tester.pumpAndSettle();
      expect(
        find.text('تصویر دیباگ برای این لایه در دسترس نیست.'),
        findsNothing,
      );

      // Reset restores default tuning and re-extracts.
      final callsBeforeReset = debugExtractor.debugCallCount;
      final resetBtn = find.byKey(const Key('vision_reset_tuning_button'));
      await tester.ensureVisible(resetBtn);
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();
      expect(debugExtractor.debugCallCount, greaterThan(callsBeforeReset));
      expect(
        debugExtractor.lastTuning.adaptiveThresholdC,
        equals(VisionLineTuning.defaults.adaptiveThresholdC),
      );
      expect(
        debugExtractor.lastTuning.minLineLengthRatio,
        equals(VisionLineTuning.defaults.minLineLengthRatio),
      );
      expect(
        debugExtractor.lastTuning.bridgeGapRatio,
        equals(VisionLineTuning.defaults.bridgeGapRatio),
      );
    },
  );

  testWidgets(
    'VisionCropEditor has >=48dp corner/edge hit targets, clamps drag bounds, and stays clean at 360x740',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var currentCrop = VisionCropRect.full;
      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: VisionCropEditor(
                  previewBytes: _kTinyPng,
                  previewWidth: 400,
                  previewHeight: 300,
                  quarterTurns: 0,
                  cropRect: currentCrop,
                  onCropChanged: (next) => currentCrop = next,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      Future<void> rebuildWithCrop() async {
        await tester.pumpWidget(
          _wrapApp(
            Scaffold(
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: VisionCropEditor(
                    previewBytes: _kTinyPng,
                    previewWidth: 400,
                    previewHeight: 300,
                    quarterTurns: 0,
                    cropRect: currentCrop,
                    onCropChanged: (next) => currentCrop = next,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      final imgRect = tester.getRect(
        find.byKey(const Key('vision_crop_rotated_box')),
      );

      // Start 20 px outside top-left corner (within 48x48 dp hit target).
      final cornerHit = imgRect.topLeft + const Offset(-20, -20);
      await tester.dragFrom(cornerHit, const Offset(60, 50));
      await rebuildWithCrop();
      expect(currentCrop.left, greaterThan(0.05));
      expect(currentCrop.top, greaterThan(0.05));
      expect(currentCrop.right, equals(1.0));
      expect(currentCrop.bottom, equals(1.0));

      // Drag far beyond right/bottom to verify clamping to [0..1] and >= 0.08 min size.
      final updatedImgRect = tester.getRect(
        find.byKey(const Key('vision_crop_rotated_box')),
      );
      final tlNow = Offset(
        updatedImgRect.left + currentCrop.left * updatedImgRect.width,
        updatedImgRect.top + currentCrop.top * updatedImgRect.height,
      );
      await tester.dragFrom(tlNow, const Offset(500, 500));
      await rebuildWithCrop();
      expect(currentCrop.left, lessThanOrEqualTo(1.0 - 0.08 + 1e-6));
      expect(currentCrop.top, lessThanOrEqualTo(1.0 - 0.08 + 1e-6));
      expect(currentCrop.width, greaterThanOrEqualTo(0.08 - 1e-6));
      expect(currentCrop.height, greaterThanOrEqualTo(0.08 - 1e-6));

      // Reset to full and drag 20 px above the top-edge midpoint (within 48x48 dp).
      currentCrop = VisionCropRect.full;
      await rebuildWithCrop();
      final topMidHit = Offset(imgRect.center.dx, imgRect.top - 20);
      await tester.dragFrom(topMidHit, const Offset(0, 40));
      await rebuildWithCrop();
      expect(currentCrop.top, greaterThan(0.05));
      expect(currentCrop.left, equals(0.0));
      expect(currentCrop.right, equals(1.0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'VisionCropEditor zoom buttons scale image accurately and map normalized crop across quarterTurns',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var currentCrop = VisionCropRect.full;
      var quarterTurns = 0;

      Widget buildEditor() => _wrapApp(
        Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: VisionCropEditor(
                previewBytes: _kTinyPng,
                previewWidth: 400,
                previewHeight: 300,
                quarterTurns: quarterTurns,
                cropRect: currentCrop,
                onCropChanged: (next) => currentCrop = next,
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildEditor());
      await tester.pumpAndSettle();

      final baseSize = tester.getSize(
        find.byKey(const Key('vision_crop_rotated_box')),
      );
      expect(find.text('1.0×'), findsOneWidget);

      // Zoom in twice: 1.0 -> 1.5 -> 2.0.
      await tester.tap(find.byKey(const Key('vision_crop_zoom_in_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('vision_crop_zoom_in_button')));
      await tester.pumpAndSettle();
      expect(find.text('2.0×'), findsOneWidget);

      final zoomedSize = tester.getSize(
        find.byKey(const Key('vision_crop_rotated_box')),
      );
      expect(zoomedSize.width, closeTo(baseSize.width * 2.0, 0.5));
      expect(zoomedSize.height, closeTo(baseSize.height * 2.0, 0.5));
      expect(tester.takeException(), isNull);

      // Zoom out once -> 1.5x, then reset view -> 1.0x.
      await tester.tap(find.byKey(const Key('vision_crop_zoom_out_button')));
      await tester.pumpAndSettle();
      expect(find.text('1.5×'), findsOneWidget);

      await tester.tap(find.byKey(const Key('vision_crop_reset_view_button')));
      await tester.pumpAndSettle();
      expect(find.text('1.0×'), findsOneWidget);

      // Rotate 90° CW, zoom to 2.0x, and drag an interior crop box corner.
      quarterTurns = 1;
      currentCrop = const VisionCropRect(
        left: 0.25,
        top: 0.25,
        right: 0.75,
        bottom: 0.75,
      );
      await tester.pumpWidget(buildEditor());
      await tester.pumpAndSettle();

      // Portrait ratio after 90° CW turn (300x400 -> height > width).
      final rotBase = tester.getSize(
        find.byKey(const Key('vision_crop_rotated_box')),
      );
      expect(rotBase.height, greaterThan(rotBase.width));

      await tester.tap(find.byKey(const Key('vision_crop_zoom_in_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('vision_crop_zoom_in_button')));
      await tester.pumpAndSettle();

      final rotZoomRect = tester.getRect(
        find.byKey(const Key('vision_crop_rotated_box')),
      );
      final tlScreen = Offset(
        rotZoomRect.left + currentCrop.left * rotZoomRect.width,
        rotZoomRect.top + currentCrop.top * rotZoomRect.height,
      );

      // Drag top-left handle by (+40, +50) screen pixels while zoomed at 2.0x.
      // Because handle dragging uses scaled image dimensions, normalized delta
      // must match (40 / rotZoomRect.width, 50 / rotZoomRect.height).
      final gesture = await tester.startGesture(tlScreen);
      await gesture.moveBy(const Offset(40, 50));
      await gesture.up();
      await tester.pumpWidget(buildEditor());
      await tester.pumpAndSettle();

      expect(
        currentCrop.left,
        closeTo(0.25 + 40.0 / rotZoomRect.width, 0.01),
      );
      expect(
        currentCrop.top,
        closeTo(0.25 + 50.0 / rotZoomRect.height, 0.01),
      );
      expect(currentCrop.right, closeTo(0.75, 1e-6));
      expect(currentCrop.bottom, closeTo(0.75, 1e-6));
      expect(tester.takeException(), isNull);
    },
  );
}

class _FakeDebugLineExtractor
    implements VisionLineExtractor, DebugVisionLineExtractor {
  _FakeDebugLineExtractor({this.segments = const [], this.includeMasks = true});

  List<DetectedSegment> segments;
  bool includeMasks;
  int debugCallCount = 0;
  VisionLineTuning lastTuning = VisionLineTuning.defaults;

  @override
  Future<VisionPreviewImage> preparePreview(Uint8List imageBytes) async {
    return VisionPreviewImage(
      previewBytes: _kTinyPng,
      fullWidth: 800,
      fullHeight: 600,
      previewWidth: 800,
      previewHeight: 600,
      exifOrientation: 1,
      decodeMs: 5,
    );
  }

  @override
  Future<VisionLineOutput> extractLines(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
  }) => extractLinesWithDebug(
    imageBytes,
    cropRect: cropRect,
    quarterTurns: quarterTurns,
    includeDebugMasks: includeMasks,
  );

  @override
  Future<VisionLineOutput> extractLinesWithDebug(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
    bool includeDebugMasks = true,
    VisionLineTuning tuning = VisionLineTuning.defaults,
  }) async {
    debugCallCount++;
    lastTuning = tuning;
    return VisionLineOutput(
      width: 800,
      height: 600,
      workWidth: 800,
      workHeight: 600,
      exifOrientation: 1,
      segments: segments,
      overlayImageBytes: _kTinyPng,
      binaryMaskPng: (includeDebugMasks && includeMasks) ? _kTinyPng : null,
      morphMaskPng: (includeDebugMasks && includeMasks) ? _kTinyPng : null,
      timings: const VisionLineTimings(
        decodeMs: 5,
        rotateCropMs: 2,
        downscaleMs: 1,
        thresholdMorphMs: 8,
        extractSegmentsMs: 3,
        totalMs: 19,
      ),
    );
  }
}
