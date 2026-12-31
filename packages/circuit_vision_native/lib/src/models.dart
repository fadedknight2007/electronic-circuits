import 'dart:typed_data';

import 'package:circuit_vision/circuit_vision.dart';

/// Normalized rectangle in `[0, 1]` relative to the rotated upright image.
class NormalizedCropRect {
  const NormalizedCropRect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  static const NormalizedCropRect full = NormalizedCropRect(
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

  NormalizedCropRect clamp() {
    final l = left.clamp(0.0, 1.0).toDouble();
    final t = top.clamp(0.0, 1.0).toDouble();
    final r = right.clamp(0.0, 1.0).toDouble();
    final b = bottom.clamp(0.0, 1.0).toDouble();
    return NormalizedCropRect(
      left: l < r ? l : r,
      top: t < b ? t : b,
      right: r > l ? r : l,
      bottom: b > t ? b : t,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NormalizedCropRect &&
          other.left == left &&
          other.top == top &&
          other.right == right &&
          other.bottom == bottom);

  @override
  int get hashCode => Object.hash(left, top, right, bottom);

  @override
  String toString() => 'NormalizedCropRect($left, $top, $right, $bottom)';
}

/// EXIF-normalized preview image returned to Flutter so the crop overlay and
/// native OpenCV pipeline share the exact same orientation and pixel frame.
class ImagePreviewResult {
  const ImagePreviewResult({
    required this.previewBytes,
    required this.fullWidth,
    required this.fullHeight,
    required this.previewWidth,
    required this.previewHeight,
    required this.exifOrientation,
    required this.decodeMs,
  });

  /// Orientation-neutral PNG bytes already transformed by `exifOrientation`.
  final Uint8List previewBytes;

  /// Upright full-resolution width before preview downscaling.
  final int fullWidth;

  /// Upright full-resolution height before preview downscaling.
  final int fullHeight;

  /// Width of [previewBytes].
  final int previewWidth;

  /// Height of [previewBytes].
  final int previewHeight;

  /// Raw EXIF orientation tag (`1..8`) detected from the input buffer.
  final int exifOrientation;

  /// Elapsed time in milliseconds for validation, decode, EXIF align, and encode.
  final int decodeMs;
}

/// Debug/profile timing breakdown for a single V2b extraction run.
class PipelineTimings {
  const PipelineTimings({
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

  @override
  String toString() =>
      'decode=${decodeMs}ms, rotateCrop=${rotateCropMs}ms, '
      'downscale=${downscaleMs}ms, thresholdMorph=${thresholdMorphMs}ms, '
      'extractSegments=${extractSegmentsMs}ms, total=${totalMs}ms';
}

/// Result of V2b line extraction in the cropped+rotated image's pixel frame.
class LineExtractionResult {
  const LineExtractionResult({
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

  /// Width of the cropped+rotated image in pixels (coordinate space of [segments]).
  final int width;

  /// Height of the cropped+rotated image in pixels (coordinate space of [segments]).
  final int height;

  /// Width of the downscaled working image (`max(workWidth, workHeight) <= maxLongSidePx`).
  final int workWidth;

  /// Height of the downscaled working image.
  final int workHeight;

  /// Raw EXIF orientation tag (`1..8`) detected from the source bytes.
  final int exifOrientation;

  /// Extracted horizontal and vertical line segments in `[0..width, 0..height]`.
  final List<DetectedSegment> segments;

  /// Orientation-neutral PNG of the cropped+rotated image for the debug overlay.
  final Uint8List overlayImageBytes;

  /// Stage-by-stage timing breakdown for benchmarking on real devices.
  final PipelineTimings timings;

  /// Optional PNG of the denoised binary ink mask (populated only when
  /// `includeDebugMasks: true`).
  final Uint8List? binaryMaskPng;

  /// Optional PNG of the combined H+V mask after morphological opening/closing
  /// (populated only when `includeDebugMasks: true`).
  final Uint8List? morphMaskPng;
}

/// Exact ONNX detector input tensor prepared using the same EXIF, rotation,
/// and crop transform as [LineExtractionResult].
///
/// Layout strictly matches `SPEC_VISION_ONDEVICE.md`:
/// - [tensor]: NCHW `[1, 3, inputSize, inputSize]` float32 BGR in `0.0..255.0`
/// - Top-left letterbox padded with `114.0`
/// - [scale]: `min(inputSize / srcWidth, inputSize / srcHeight)`
class LetterboxInput {
  const LetterboxInput({
    required this.tensor,
    required this.scale,
    required this.srcWidth,
    required this.srcHeight,
    required this.inputSize,
    required this.uprightPngBytes,
  });

  final Float32List tensor;
  final double scale;
  final int srcWidth;
  final int srcHeight;
  final int inputSize;
  final Uint8List uprightPngBytes;
}
