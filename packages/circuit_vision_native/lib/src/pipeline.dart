import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:circuit_vision/circuit_vision.dart';
import 'package:dartcv4/dartcv.dart' as cv;

import 'config.dart';
import 'errors.dart';
import 'exif.dart';
import 'models.dart';
import 'segment_extraction.dart';

/// Abstract boundary for native image decoding, EXIF alignment, crop/rotate,
/// and H/V line extraction so Flutter widget tests can substitute a fake.
abstract class VisionNativeEngine {
  /// Validates JPEG/PNG bytes, decodes off the UI thread, applies EXIF
  /// orientation, and returns orientation-neutral PNG preview bytes.
  Future<ImagePreviewResult> preparePreview(
    Uint8List imageBytes, {
    LineExtractionConfig config = const LineExtractionConfig(),
  });

  /// Runs the full V2b pipeline off the UI thread:
  /// validate -> decode (EXIF-ignored) -> apply EXIF -> user 90° rotate ->
  /// user crop -> downscale (long side <= maxLongSidePx) -> grayscale ->
  /// adaptive threshold (ink white) -> denoise -> separate H/V morphological
  /// openings -> one [DetectedSegment] per line in cropped-image pixels.
  Future<LineExtractionResult> extractLines(
    Uint8List imageBytes, {
    NormalizedCropRect cropRect = NormalizedCropRect.full,
    int quarterTurns = 0,
    LineExtractionConfig config = const LineExtractionConfig(),
    bool includeDebugMasks = false,
    List<PixelBox> excludeBoxes = const [],
  });

  /// Runs the exact same EXIF + 90° rotate + crop pass as [extractLines] and
  /// returns a top-left letterboxed BGR NCHW float32 (`0..255`, pad `114`)
  /// tensor plus upright PNG bytes for `VisionReviewScreen.sourceImage`.
  Future<LetterboxInput> prepareModelInput(
    Uint8List imageBytes, {
    NormalizedCropRect cropRect = NormalizedCropRect.full,
    int quarterTurns = 0,
    int inputSize = 640,
  });
}

/// Callback for receiving stage-by-stage timing logs in debug/profile builds.
typedef VisionTimingLogger = void Function(String message);

/// Production implementation backed by `dartcv4: 2.3.3` (core, imgproc, imgcodecs).
class DartCvVisionEngine implements VisionNativeEngine {
  const DartCvVisionEngine({this.timingLogger});

  final VisionTimingLogger? timingLogger;

  @override
  Future<ImagePreviewResult> preparePreview(
    Uint8List imageBytes, {
    LineExtractionConfig config = const LineExtractionConfig(),
  }) async {
    final copy = Uint8List.fromList(imageBytes);
    final result = await Isolate.run(() => _preparePreviewSync(copy, config));
    timingLogger?.call(
      '[V2b preview] full=${result.fullWidth}x${result.fullHeight}, '
      'preview=${result.previewWidth}x${result.previewHeight}, '
      'exif=${result.exifOrientation}, decode=${result.decodeMs}ms',
    );
    return result;
  }

  @override
  Future<LineExtractionResult> extractLines(
    Uint8List imageBytes, {
    NormalizedCropRect cropRect = NormalizedCropRect.full,
    int quarterTurns = 0,
    LineExtractionConfig config = const LineExtractionConfig(),
    bool includeDebugMasks = false,
    List<PixelBox> excludeBoxes = const [],
  }) async {
    final copy = Uint8List.fromList(imageBytes);
    final clampedCrop = cropRect.clamp();
    final normalizedTurns = ((quarterTurns % 4) + 4) % 4;
    final boxCopy = List<PixelBox>.of(excludeBoxes, growable: false);
    final result = await Isolate.run(
      () => _extractLinesSync(
        copy,
        clampedCrop,
        normalizedTurns,
        config,
        includeDebugMasks: includeDebugMasks,
        excludeBoxes: boxCopy,
      ),
    );
    timingLogger?.call(
      '[V2b extract] cropped=${result.width}x${result.height}, '
      'work=${result.workWidth}x${result.workHeight}, '
      'exif=${result.exifOrientation}, masked=${boxCopy.length}, '
      'segments=${result.segments.length}, ${result.timings}',
    );
    return result;
  }

  @override
  Future<LetterboxInput> prepareModelInput(
    Uint8List imageBytes, {
    NormalizedCropRect cropRect = NormalizedCropRect.full,
    int quarterTurns = 0,
    int inputSize = 640,
  }) async {
    final copy = Uint8List.fromList(imageBytes);
    final clampedCrop = cropRect.clamp();
    final normalizedTurns = ((quarterTurns % 4) + 4) % 4;
    final sw = Stopwatch()..start();
    final result = await Isolate.run(
      () => _prepareModelInputSync(
        copy,
        clampedCrop,
        normalizedTurns,
        inputSize,
      ),
    );
    sw.stop();
    timingLogger?.call(
      '[V2c tensor] src=${result.srcWidth}x${result.srcHeight}, '
      'S=${result.inputSize}, scale=${result.scale.toStringAsFixed(4)}, '
      'prep=${sw.elapsedMilliseconds}ms',
    );
    return result;
  }
}

/// Runs preview decode + EXIF alignment synchronously on the current isolate.
/// Exposed for native unit tests.
ImagePreviewResult preparePreviewSyncForTest(
  Uint8List imageBytes, {
  LineExtractionConfig config = const LineExtractionConfig(),
}) => _preparePreviewSync(imageBytes, config);

/// Runs line extraction synchronously on the current isolate.
/// Exposed for native unit tests.
LineExtractionResult extractLinesSyncForTest(
  Uint8List imageBytes, {
  NormalizedCropRect cropRect = NormalizedCropRect.full,
  int quarterTurns = 0,
  LineExtractionConfig config = const LineExtractionConfig(),
  bool includeDebugMasks = false,
  List<PixelBox> excludeBoxes = const [],
}) => _extractLinesSync(
  imageBytes,
  cropRect.clamp(),
  ((quarterTurns % 4) + 4) % 4,
  config,
  includeDebugMasks: includeDebugMasks,
  excludeBoxes: excludeBoxes,
);

/// Runs model input tensor preparation synchronously on the current isolate.
/// Exposed for native unit tests.
LetterboxInput prepareModelInputSyncForTest(
  Uint8List imageBytes, {
  NormalizedCropRect cropRect = NormalizedCropRect.full,
  int quarterTurns = 0,
  int inputSize = 640,
}) => _prepareModelInputSync(
  imageBytes,
  cropRect.clamp(),
  ((quarterTurns % 4) + 4) % 4,
  inputSize,
);

ImagePreviewResult _preparePreviewSync(
  Uint8List imageBytes,
  LineExtractionConfig config,
) {
  final sw = Stopwatch()..start();
  detectSupportedImageFormat(imageBytes);
  final exifOrientation = parseExifOrientation(imageBytes);

  cv.Mat? decoded;
  cv.Mat? oriented;
  cv.Mat? preview;
  try {
    decoded = _decodeIgnoringExif(imageBytes);
    oriented = _applyExifOrientation(decoded, exifOrientation);
    final fullWidth = oriented.cols;
    final fullHeight = oriented.rows;

    preview = _downscaleIfNeeded(oriented, config.previewMaxLongSidePx);
    final (ok, encoded) = cv.imencode('.png', preview);
    if (!ok || encoded.isEmpty) {
      throw const VisionNativeException(
        VisionNativeErrorCode.processingFailed,
        'آماده‌سازی پیش‌نمایش تصویر با خطا مواجه شد.',
      );
    }
    sw.stop();
    return ImagePreviewResult(
      previewBytes: encoded,
      fullWidth: fullWidth,
      fullHeight: fullHeight,
      previewWidth: preview.cols,
      previewHeight: preview.rows,
      exifOrientation: exifOrientation,
      decodeMs: sw.elapsedMilliseconds,
    );
  } on VisionNativeException {
    rethrow;
  } catch (e) {
    throw VisionNativeException(
      VisionNativeErrorCode.decodeFailed,
      'تصویر خراب یا ناخوانا است. لطفاً یک فایل JPEG یا PNG سالم انتخاب کنید.',
      detail: e.toString(),
    );
  } finally {
    if (preview != null && !identical(preview, oriented)) {
      preview.dispose();
    }
    if (oriented != null && !identical(oriented, decoded)) {
      oriented.dispose();
    }
    decoded?.dispose();
  }
}

LetterboxInput _prepareModelInputSync(
  Uint8List imageBytes,
  NormalizedCropRect cropRect,
  int quarterTurns,
  int inputSize,
) {
  if (inputSize <= 0) {
    throw const VisionNativeException(
      VisionNativeErrorCode.processingFailed,
      'اندازه ورودی مدل نامعتبر است.',
    );
  }
  detectSupportedImageFormat(imageBytes);
  final exifOrientation = parseExifOrientation(imageBytes);

  cv.Mat? decoded;
  cv.Mat? oriented;
  cv.Mat? rotated;
  cv.Mat? cropped;
  cv.Mat? previewPngMat;
  cv.Mat? resized;
  cv.Mat? padded;

  try {
    decoded = _decodeIgnoringExif(imageBytes);
    oriented = _applyExifOrientation(decoded, exifOrientation);
    rotated = _applyQuarterTurns(oriented, quarterTurns);
    cropped = _cropMat(rotated, cropRect);
    final srcWidth = cropped.cols;
    final srcHeight = cropped.rows;

    // Encode upright display image (capped to 1600 long side to keep memory light).
    previewPngMat = _downscaleIfNeeded(cropped, 1600);
    final (okPng, uprightPngBytes) = cv.imencode('.png', previewPngMat);
    if (!okPng || uprightPngBytes.isEmpty) {
      throw const VisionNativeException(
        VisionNativeErrorCode.processingFailed,
        'آماده‌سازی تصویر برای تشخیص اجزا با خطا مواجه شد.',
      );
    }

    // Exact SPEC_VISION_ONDEVICE.md preprocessing:
    // BGR, 0..255, float32, NCHW [1, 3, S, S], top-left letterbox pad 114.
    final scale = math.min(inputSize / srcHeight, inputSize / srcWidth);
    final newW = math.max(1, (srcWidth * scale).round()).clamp(1, inputSize);
    final newH = math.max(1, (srcHeight * scale).round()).clamp(1, inputSize);

    resized = cv.resize(
      cropped,
      (newW, newH),
      interpolation: cv.INTER_LINEAR,
    );
    padded = cv.Mat.fromScalar(
      inputSize,
      inputSize,
      cv.MatType.CV_8UC3,
      cv.Scalar(114, 114, 114, 0),
    );
    final roi = padded.region(cv.Rect(0, 0, newW, newH));
    try {
      resized.copyTo(roi);
    } finally {
      roi.dispose();
    }

    final hw = inputSize * inputSize;
    final tensor = Float32List(3 * hw);
    final bgr = padded.data;
    final gOffset = hw;
    final rOffset = 2 * hw;
    for (var i = 0; i < hw; i++) {
      final px = i * 3;
      tensor[i] = bgr[px].toDouble(); // B
      tensor[gOffset + i] = bgr[px + 1].toDouble(); // G
      tensor[rOffset + i] = bgr[px + 2].toDouble(); // R
    }

    return LetterboxInput(
      tensor: tensor,
      scale: scale,
      srcWidth: srcWidth,
      srcHeight: srcHeight,
      inputSize: inputSize,
      uprightPngBytes: uprightPngBytes,
    );
  } on VisionNativeException {
    rethrow;
  } catch (e) {
    throw VisionNativeException(
      VisionNativeErrorCode.processingFailed,
      'خطا در آماده‌سازی ورودی مدل تشخیص اجزا.',
      detail: e.toString(),
    );
  } finally {
    padded?.dispose();
    resized?.dispose();
    if (previewPngMat != null && !identical(previewPngMat, cropped)) {
      previewPngMat.dispose();
    }
    if (cropped != null && !identical(cropped, rotated)) {
      cropped.dispose();
    }
    if (rotated != null && !identical(rotated, oriented)) {
      rotated.dispose();
    }
    if (oriented != null && !identical(oriented, decoded)) {
      oriented.dispose();
    }
    decoded?.dispose();
  }
}

LineExtractionResult _extractLinesSync(
  Uint8List imageBytes,
  NormalizedCropRect cropRect,
  int quarterTurns,
  LineExtractionConfig config, {
  required bool includeDebugMasks,
  List<PixelBox> excludeBoxes = const [],
}) {
  final totalSw = Stopwatch()..start();
  final stageSw = Stopwatch()..start();

  detectSupportedImageFormat(imageBytes);
  final exifOrientation = parseExifOrientation(imageBytes);

  cv.Mat? decoded;
  cv.Mat? oriented;
  cv.Mat? rotated;
  cv.Mat? cropped;
  cv.Mat? work;
  cv.Mat? gray;
  cv.CLAHE? clahe;
  cv.Mat? normalizedGray;
  cv.Mat? blurred;
  cv.Mat? binary;
  cv.Mat? hKernel;
  cv.Mat? hMask;
  cv.Mat? hCloseKernel;
  cv.Mat? hClosed;
  cv.Mat? vKernel;
  cv.Mat? vMask;
  cv.Mat? vCloseKernel;
  cv.Mat? vClosed;
  cv.Mat? morphCombined;

  try {
    // 1. Decode ignoring OpenCV's internal EXIF handling, then apply our
    //    canonical EXIF orientation transform so UI preview and OpenCV match.
    decoded = _decodeIgnoringExif(imageBytes);
    oriented = _applyExifOrientation(decoded, exifOrientation);
    final decodeMs = stageSw.elapsedMilliseconds;
    stageSw.reset();

    // 2. Apply user 90° CW rotations BEFORE cropping so the normalized crop
    //    rect matches Flutter's `RotatedBox(quarterTurns: ...)` screen space.
    rotated = _applyQuarterTurns(oriented, quarterTurns);
    cropped = _cropMat(rotated, cropRect);
    final croppedWidth = cropped.cols;
    final croppedHeight = cropped.rows;
    final rotateCropMs = stageSw.elapsedMilliseconds;
    stageSw.reset();

    // 3. Downscale so the longer side is at most `maxLongSidePx`.
    work = _downscaleIfNeeded(cropped, config.maxLongSidePx);
    final workWidth = work.cols;
    final workHeight = work.rows;
    final scaleX = croppedWidth / workWidth;
    final scaleY = croppedHeight / workHeight;

    final (okOverlay, overlayBytes) = cv.imencode('.png', work);
    if (!okOverlay || overlayBytes.isEmpty) {
      throw const VisionNativeException(
        VisionNativeErrorCode.processingFailed,
        'آماده‌سازی تصویر برای نمایش خطوط با خطا مواجه شد.',
      );
    }
    final downscaleMs = stageSw.elapsedMilliseconds;
    stageSw.reset();

    // 4. Grayscale -> optional CLAHE -> light pre-blur -> adaptive threshold (ink white) -> denoise.
    gray = cv.cvtColor(work, cv.COLOR_BGR2GRAY);
    final cv.Mat contrastInput;
    if (config.useContrastNormalization) {
      clahe = cv.createCLAHE(
        clipLimit: config.claheClipLimit,
        tileGridSize: (8, 8),
      );
      normalizedGray = clahe.apply(gray);
      contrastInput = normalizedGray;
    } else {
      contrastInput = gray;
    }
    final preBlurK = config.resolvePreBlurKernelSize(workWidth, workHeight);
    final cv.Mat threshInput;
    if (preBlurK >= 3) {
      blurred = cv.gaussianBlur(contrastInput, (preBlurK, preBlurK), 0);
      threshInput = blurred;
    } else {
      threshInput = contrastInput;
    }

    final blockSize = config.resolveAdaptiveBlockSize(workWidth, workHeight);
    binary = cv.adaptiveThreshold(
      threshInput,
      255,
      cv.ADAPTIVE_THRESH_GAUSSIAN_C,
      cv.THRESH_BINARY_INV,
      blockSize,
      config.adaptiveThresholdC,
    );

    final minSpeckleArea = config.resolveDenoiseMinAreaPx(
      workWidth,
      workHeight,
    );
    if (minSpeckleArea > 1) {
      _removeSmallSpecklesInPlace(binary, minSpeckleArea);
    }

    // Mask out detected component/text regions BEFORE H/V morphological openings.
    if (excludeBoxes.isNotEmpty) {
      final invScaleX = workWidth / croppedWidth;
      final invScaleY = workHeight / croppedHeight;
      final black = cv.Scalar.all(0);
      for (final box in excludeBoxes) {
        final x0 = (box.left * invScaleX).floor().clamp(0, workWidth - 1);
        final y0 = (box.top * invScaleY).floor().clamp(0, workHeight - 1);
        final x1 = (box.right * invScaleX).ceil().clamp(0, workWidth);
        final y1 = (box.bottom * invScaleY).ceil().clamp(0, workHeight);
        if (x1 > x0 && y1 > y0) {
          cv.rectangle(
            binary,
            cv.Rect(x0, y0, x1 - x0, y1 - y0),
            black,
            thickness: -1,
          );
        }
      }
    }

    // 5. Separate horizontal and vertical morphological openings.
    final minLineLen = config.resolveMinLineLengthPx(workWidth, workHeight);
    final maxThickness = config.resolveMaxLineThicknessPx(
      workWidth,
      workHeight,
    );
    final bridgeGap = config.resolveBridgeGapPx(workWidth, workHeight);

    var hOpenLen = math.min(minLineLen, math.max(3, workWidth));
    if (hOpenLen.isEven) hOpenLen = math.max(3, hOpenLen - 1);
    hKernel = cv.getStructuringElement(cv.MORPH_RECT, (hOpenLen, 1));
    hMask = cv.morphologyEx(binary, cv.MORPH_OPEN, hKernel);
    final cv.Mat hFinal;
    if (bridgeGap >= 3 && workWidth >= bridgeGap) {
      final hGap = bridgeGap.isEven ? bridgeGap - 1 : bridgeGap;
      hCloseKernel = cv.getStructuringElement(cv.MORPH_RECT, (hGap, 1));
      hClosed = cv.morphologyEx(hMask, cv.MORPH_CLOSE, hCloseKernel);
      hFinal = hClosed;
    } else {
      hFinal = hMask;
    }

    var vOpenLen = math.min(minLineLen, math.max(3, workHeight));
    if (vOpenLen.isEven) vOpenLen = math.max(3, vOpenLen - 1);
    vKernel = cv.getStructuringElement(cv.MORPH_RECT, (1, vOpenLen));
    vMask = cv.morphologyEx(binary, cv.MORPH_OPEN, vKernel);
    final cv.Mat vFinal;
    if (bridgeGap >= 3 && workHeight >= bridgeGap) {
      final vGap = bridgeGap.isEven ? bridgeGap - 1 : bridgeGap;
      vCloseKernel = cv.getStructuringElement(cv.MORPH_RECT, (1, vGap));
      vClosed = cv.morphologyEx(vMask, cv.MORPH_CLOSE, vCloseKernel);
      vFinal = vClosed;
    } else {
      vFinal = vMask;
    }
    Uint8List? binaryMaskPng;
    Uint8List? morphMaskPng;
    if (includeDebugMasks) {
      final (okBin, binBytes) = cv.imencode('.png', binary);
      if (okBin && binBytes.isNotEmpty) {
        binaryMaskPng = binBytes;
      }
      morphCombined = cv.bitwiseOR(hFinal, vFinal);
      final (okMorph, morphBytes) = cv.imencode('.png', morphCombined);
      if (okMorph && morphBytes.isNotEmpty) {
        morphMaskPng = morphBytes;
      }
    }

    final thresholdMorphMs = stageSw.elapsedMilliseconds;
    stageSw.reset();

    // 6. Connected components -> one DetectedSegment per H/V line.
    final candidates = <AxisLineCandidate>[
      ..._extractAxisCandidates(
        hFinal,
        orientation: AxisLineOrientation.horizontal,
        minLengthPx: minLineLen,
        maxThicknessPx: maxThickness,
        minAspectRatio: config.minAspectRatio,
      ),
      ..._extractAxisCandidates(
        vFinal,
        orientation: AxisLineOrientation.vertical,
        minLengthPx: minLineLen,
        maxThicknessPx: maxThickness,
        minAspectRatio: config.minAspectRatio,
      ),
    ];

    final segments = mergeAndScaleAxisLines(
      candidates: candidates,
      mergeGapPx: config.resolveMergeGapPx(workWidth, workHeight),
      mergeOffsetPx: config.resolveMergeOffsetPx(workWidth, workHeight),
      minLengthPx: minLineLen.toDouble(),
      scaleX: scaleX,
      scaleY: scaleY,
    );
    final extractSegmentsMs = stageSw.elapsedMilliseconds;
    totalSw.stop();

    return LineExtractionResult(
      width: croppedWidth,
      height: croppedHeight,
      workWidth: workWidth,
      workHeight: workHeight,
      exifOrientation: exifOrientation,
      segments: List<DetectedSegment>.unmodifiable(segments),
      overlayImageBytes: overlayBytes,
      binaryMaskPng: binaryMaskPng,
      morphMaskPng: morphMaskPng,
      timings: PipelineTimings(
        decodeMs: decodeMs,
        rotateCropMs: rotateCropMs,
        downscaleMs: downscaleMs,
        thresholdMorphMs: thresholdMorphMs,
        extractSegmentsMs: extractSegmentsMs,
        totalMs: totalSw.elapsedMilliseconds,
      ),
    );
  } on VisionNativeException {
    rethrow;
  } catch (e) {
    throw VisionNativeException(
      VisionNativeErrorCode.processingFailed,
      'خطا در پردازش تصویر و استخراج خطوط مدار.',
      detail: e.toString(),
    );
  } finally {
    morphCombined?.dispose();
    vClosed?.dispose();
    vMask?.dispose();
    vCloseKernel?.dispose();
    vKernel?.dispose();
    hClosed?.dispose();
    hMask?.dispose();
    hCloseKernel?.dispose();
    hKernel?.dispose();
    binary?.dispose();
    blurred?.dispose();
    normalizedGray?.dispose();
    clahe?.dispose();
    gray?.dispose();
    if (work != null && !identical(work, cropped)) {
      work.dispose();
    }
    if (cropped != null && !identical(cropped, rotated)) {
      cropped.dispose();
    }
    if (rotated != null && !identical(rotated, oriented)) {
      rotated.dispose();
    }
    if (oriented != null && !identical(oriented, decoded)) {
      oriented.dispose();
    }
    decoded?.dispose();
  }
}

cv.Mat _decodeIgnoringExif(Uint8List imageBytes) {
  final cv.Mat mat;
  try {
    mat = cv.imdecode(
      imageBytes,
      cv.IMREAD_COLOR | cv.IMREAD_IGNORE_ORIENTATION,
    );
  } catch (e) {
    throw VisionNativeException(
      VisionNativeErrorCode.decodeFailed,
      'تصویر خراب یا ناخوانا است. لطفاً یک فایل JPEG یا PNG سالم انتخاب کنید.',
      detail: e.toString(),
    );
  }
  if (mat.isEmpty || mat.rows <= 0 || mat.cols <= 0) {
    mat.dispose();
    throw const VisionNativeException(
      VisionNativeErrorCode.decodeFailed,
      'تصویر خراب یا ناخوانا است. لطفاً یک فایل JPEG یا PNG سالم انتخاب کنید.',
    );
  }
  return mat;
}

cv.Mat _applyExifOrientation(cv.Mat src, int orientation) {
  switch (orientation) {
    case 2:
      return cv.flip(src, 1);
    case 3:
      return cv.rotate(src, cv.ROTATE_180);
    case 4:
      return cv.flip(src, 0);
    case 5:
      final rot = cv.rotate(src, cv.ROTATE_90_CLOCKWISE);
      try {
        return cv.flip(rot, 1);
      } finally {
        rot.dispose();
      }
    case 6:
      return cv.rotate(src, cv.ROTATE_90_CLOCKWISE);
    case 7:
      final rot = cv.rotate(src, cv.ROTATE_90_COUNTERCLOCKWISE);
      try {
        return cv.flip(rot, 1);
      } finally {
        rot.dispose();
      }
    case 8:
      return cv.rotate(src, cv.ROTATE_90_COUNTERCLOCKWISE);
    case 1:
    default:
      return src;
  }
}

cv.Mat _applyQuarterTurns(cv.Mat src, int quarterTurns) {
  switch (quarterTurns) {
    case 1:
      return cv.rotate(src, cv.ROTATE_90_CLOCKWISE);
    case 2:
      return cv.rotate(src, cv.ROTATE_180);
    case 3:
      return cv.rotate(src, cv.ROTATE_90_COUNTERCLOCKWISE);
    case 0:
    default:
      return src;
  }
}

cv.Mat _cropMat(cv.Mat src, NormalizedCropRect cropRect) {
  final c = cropRect.clamp();
  if (c.left <= 0.0 && c.top <= 0.0 && c.right >= 1.0 && c.bottom >= 1.0) {
    return src;
  }
  final x0 = (c.left * src.cols).round().clamp(0, src.cols - 1);
  final y0 = (c.top * src.rows).round().clamp(0, src.rows - 1);
  final x1 = (c.right * src.cols).round().clamp(x0 + 1, src.cols);
  final y1 = (c.bottom * src.rows).round().clamp(y0 + 1, src.rows);
  final w = x1 - x0;
  final h = y1 - y0;
  if (w < 8 || h < 8) {
    throw const VisionNativeException(
      VisionNativeErrorCode.invalidCrop,
      'کادر برش خیلی کوچک است. لطفاً بخش بزرگ‌تری از مدار را انتخاب کنید.',
    );
  }
  final view = src.region(cv.Rect(x0, y0, w, h));
  try {
    return view.clone();
  } finally {
    view.dispose();
  }
}

cv.Mat _downscaleIfNeeded(cv.Mat src, int maxLongSidePx) {
  final longSide = math.max(src.cols, src.rows);
  if (longSide <= maxLongSidePx) {
    return src;
  }
  final scale = maxLongSidePx / longSide;
  final targetW = math.max(1, (src.cols * scale).round());
  final targetH = math.max(1, (src.rows * scale).round());
  return cv.resize(src, (targetW, targetH), interpolation: cv.INTER_AREA);
}

void _removeSmallSpecklesInPlace(cv.Mat binary, int minAreaPx) {
  cv.Mat? labels;
  cv.Mat? stats;
  cv.Mat? centroids;
  try {
    labels = cv.Mat.empty();
    stats = cv.Mat.empty();
    centroids = cv.Mat.empty();
    final numLabels = cv.connectedComponentsWithStats(
      binary,
      labels,
      stats,
      centroids,
      8,
      cv.MatType.CV_32S,
      cv.CCL_DEFAULT,
    );
    if (numLabels <= 1) return;

    final keep = List<bool>.filled(numLabels, false);
    for (var i = 1; i < numLabels; i++) {
      final area = stats.at<int>(i, cv.CC_STAT_AREA);
      if (area >= minAreaPx) {
        keep[i] = true;
      }
    }

    if (binary.isContinuous && labels.isContinuous) {
      final binData = binary.data;
      final labelBytes = labels.data;
      final labelData = labelBytes.buffer.asInt32List(
        labelBytes.offsetInBytes,
        labels.total,
      );
      for (var i = 0; i < labelData.length; i++) {
        final lbl = labelData[i];
        if (lbl > 0 && !keep[lbl]) {
          binData[i] = 0;
        }
      }
    } else {
      for (var r = 0; r < binary.rows; r++) {
        for (var c = 0; c < binary.cols; c++) {
          final lbl = labels.at<int>(r, c);
          if (lbl > 0 && !keep[lbl]) {
            binary.set<int>(r, c, 0);
          }
        }
      }
    }
  } finally {
    centroids?.dispose();
    stats?.dispose();
    labels?.dispose();
  }
}

List<AxisLineCandidate> _extractAxisCandidates(
  cv.Mat mask, {
  required AxisLineOrientation orientation,
  required int minLengthPx,
  required int maxThicknessPx,
  required double minAspectRatio,
}) {
  cv.Mat? labels;
  cv.Mat? stats;
  cv.Mat? centroids;
  try {
    labels = cv.Mat.empty();
    stats = cv.Mat.empty();
    centroids = cv.Mat.empty();
    final numLabels = cv.connectedComponentsWithStats(
      mask,
      labels,
      stats,
      centroids,
      8,
      cv.MatType.CV_32S,
      cv.CCL_DEFAULT,
    );

    final candidates = <AxisLineCandidate>[];
    for (var i = 1; i < numLabels; i++) {
      final left = stats.at<int>(i, cv.CC_STAT_LEFT);
      final top = stats.at<int>(i, cv.CC_STAT_TOP);
      final width = stats.at<int>(i, cv.CC_STAT_WIDTH);
      final height = stats.at<int>(i, cv.CC_STAT_HEIGHT);
      final area = stats.at<int>(i, cv.CC_STAT_AREA);

      if (width <= 0 || height <= 0 || area <= 0) continue;

      final double length;
      final double thickness;
      final double start;
      final double end;
      final double center;

      if (orientation == AxisLineOrientation.horizontal) {
        length = width.toDouble();
        thickness = height.toDouble();
        start = left.toDouble();
        end = (left + width - 1).toDouble();
        center = centroids.at<double>(i, 1);
      } else {
        length = height.toDouble();
        thickness = width.toDouble();
        start = top.toDouble();
        end = (top + height - 1).toDouble();
        center = centroids.at<double>(i, 0);
      }

      if (length < minLengthPx) continue;
      if (thickness > maxThicknessPx) continue;
      if (length / thickness < minAspectRatio) continue;

      final fillRatio = (area / (width * height)).clamp(0.0, 1.0);
      candidates.add(
        AxisLineCandidate(
          orientation: orientation,
          start: start,
          end: end,
          center: center,
          thickness: thickness,
          fillRatio: fillRatio,
        ),
      );
    }
    return candidates;
  } finally {
    centroids?.dispose();
    stats?.dispose();
    labels?.dispose();
  }
}
