import 'dart:typed_data';

import 'package:circuit_vision/circuit_vision.dart';
import 'package:circuit_vision_native/circuit_vision_native.dart'
    show LetterboxInput;

/// Normalized crop rectangle in `[0, 1]` relative to the rotated upright image.
class VisionCropRect {
  const VisionCropRect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  static const VisionCropRect full = VisionCropRect(
    left: 0.0,
    top: 0.0,
    right: 1.0,
    bottom: 1.0,
  );

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => right - left;
  double get height => bottom - top;

  VisionCropRect copyWith({
    double? left,
    double? top,
    double? right,
    double? bottom,
  }) {
    return VisionCropRect(
      left: left ?? this.left,
      top: top ?? this.top,
      right: right ?? this.right,
      bottom: bottom ?? this.bottom,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VisionCropRect &&
          other.left == left &&
          other.top == top &&
          other.right == right &&
          other.bottom == bottom);

  @override
  int get hashCode => Object.hash(left, top, right, bottom);
}

/// EXIF-normalized preview image returned by [VisionLineExtractor.preparePreview].
class VisionPreviewImage {
  const VisionPreviewImage({
    required this.previewBytes,
    required this.fullWidth,
    required this.fullHeight,
    required this.previewWidth,
    required this.previewHeight,
    required this.exifOrientation,
    required this.decodeMs,
  });

  final Uint8List previewBytes;
  final int fullWidth;
  final int fullHeight;
  final int previewWidth;
  final int previewHeight;
  final int exifOrientation;
  final int decodeMs;
}

/// Stage-by-stage timing metrics for real-device benchmarking.
class VisionLineTimings {
  const VisionLineTimings({
    required this.decodeMs,
    required this.rotateCropMs,
    required this.downscaleMs,
    required this.thresholdMorphMs,
    required this.extractSegmentsMs,
    required this.totalMs,
  });

  final int decodeMs;
  final int rotateCropMs;
  final int downscaleMs;
  final int thresholdMorphMs;
  final int extractSegmentsMs;
  final int totalMs;
}

/// Output of V2b line extraction in the cropped+rotated image's pixel space.
class VisionLineOutput {
  const VisionLineOutput({
    required this.width,
    required this.height,
    required this.workWidth,
    required this.workHeight,
    required this.exifOrientation,
    required this.segments,
    required this.overlayImageBytes,
    required this.timings,
    this.binaryMaskPng,
    this.morphMaskPng,
  });

  final int width;
  final int height;
  final int workWidth;
  final int workHeight;
  final int exifOrientation;
  final List<DetectedSegment> segments;
  final Uint8List overlayImageBytes;
  final VisionLineTimings timings;
  final Uint8List? binaryMaskPng;
  final Uint8List? morphMaskPng;
}

/// Interactive slider overrides for V2b real-photo line extraction tuning.
class VisionLineTuning {
  const VisionLineTuning({
    this.adaptiveThresholdC = 7.0,
    this.minLineLengthRatio = 0.025,
    this.bridgeGapRatio = 0.008,
  });

  static const VisionLineTuning defaults = VisionLineTuning();

  final double adaptiveThresholdC;
  final double minLineLengthRatio;
  final double bridgeGapRatio;

  double get mergeGapRatio => (bridgeGapRatio * 3.0).clamp(0.008, 0.06);

  VisionLineTuning copyWith({
    double? adaptiveThresholdC,
    double? minLineLengthRatio,
    double? bridgeGapRatio,
  }) {
    return VisionLineTuning(
      adaptiveThresholdC: adaptiveThresholdC ?? this.adaptiveThresholdC,
      minLineLengthRatio: minLineLengthRatio ?? this.minLineLengthRatio,
      bridgeGapRatio: bridgeGapRatio ?? this.bridgeGapRatio,
    );
  }
}

/// App-level exception carrying a user-facing Persian message.
class VisionLineException implements Exception {
  const VisionLineException(this.persianMessage, {this.detail});

  final String persianMessage;
  final String? detail;

  @override
  String toString() => detail == null
      ? 'VisionLineException: $persianMessage'
      : 'VisionLineException: $persianMessage [$detail]';
}

/// Single abstract interface between `apps/circuit_app` and
/// `packages/circuit_vision_native` so widget tests inject a fake without
/// importing or calling native OpenCV code.
abstract class VisionLineExtractor {
  Future<VisionPreviewImage> preparePreview(Uint8List imageBytes);

  Future<VisionLineOutput> extractLines(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
  });
}

/// Optional extended interface implemented by engines that support debug mask
/// PNG outputs and live real-photo threshold tuning without breaking existing
/// [VisionLineExtractor] test fakes.
abstract interface class DebugVisionLineExtractor {
  Future<VisionLineOutput> extractLinesWithDebug(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
    bool includeDebugMasks = true,
    VisionLineTuning tuning = VisionLineTuning.defaults,
  });
}

/// Optional V2c interface for preparing exact `[1,3,640,640]` model input
/// tensors and extracting wires after masking out detected symbols & text.
abstract interface class ModelInputVisionLineExtractor {
  Future<LetterboxInput> prepareModelInput(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
    int inputSize = 640,
  });

  Future<VisionLineOutput> extractLinesMasked(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
    List<PixelBox> excludeBoxes = const [],
    bool includeDebugMasks = true,
    VisionLineTuning tuning = VisionLineTuning.defaults,
  });
}

/// Source requested when picking an image.
enum VisionImagePickSource { camera, gallery, file }

/// Result of picking a raw image file from camera, gallery, or disk.
class PickedVisionImage {
  const PickedVisionImage({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Abstract image picker interface so widget tests can fake camera/gallery/file.
abstract class VisionImagePicker {
  Future<PickedVisionImage?> pick(VisionImagePickSource source);
}
