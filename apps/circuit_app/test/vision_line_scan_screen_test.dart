import 'dart:convert';
import 'dart:typed_data';

import 'package:circuit_app/screens/vision_line_scan_screen.dart';
import 'package:circuit_app/services/vision_line_extractor.dart';
import 'package:circuit_app/utils/typography.dart';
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
}
