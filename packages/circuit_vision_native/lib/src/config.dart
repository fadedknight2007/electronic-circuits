import 'dart:math' as math;

/// All V2b line-extraction thresholds in one immutable config object.
///
/// Every spatial threshold is expressed relative to the working image size so
/// the same configuration works across small synthetic canvases and downscaled
/// 12 MP phone photographs.
class LineExtractionConfig {
  const LineExtractionConfig({
    this.maxLongSidePx = 1600,
    this.previewMaxLongSidePx = 1600,
    this.preBlurKernelRatio = 0.002,
    this.adaptiveBlockSizeRatio = 0.035,
    this.adaptiveThresholdC = 10.0,
    this.denoiseMinAreaRatio = 0.000015,
    this.minLineLengthRatio = 0.045,
    this.maxLineThicknessRatio = 0.03,
    this.minAspectRatio = 2.5,
    this.bridgeGapRatio = 0.004,
    this.mergeGapRatio = 0.012,
    this.mergeOffsetRatio = 0.006,
    this.maxCropAspectWarning = 10.0,
  }) : assert(maxLongSidePx >= 64, 'maxLongSidePx must be >= 64'),
       assert(previewMaxLongSidePx >= 64, 'previewMaxLongSidePx must be >= 64'),
       assert(preBlurKernelRatio >= 0.0, 'preBlurKernelRatio must be >= 0'),
       assert(
         adaptiveBlockSizeRatio > 0.0 && adaptiveBlockSizeRatio < 1.0,
         'adaptiveBlockSizeRatio must be in (0, 1)',
       ),
       assert(adaptiveThresholdC >= 0.0, 'adaptiveThresholdC must be >= 0'),
       assert(denoiseMinAreaRatio >= 0.0, 'denoiseMinAreaRatio must be >= 0'),
       assert(
         minLineLengthRatio > 0.0 && minLineLengthRatio < 1.0,
         'minLineLengthRatio must be in (0, 1)',
       ),
       assert(
         maxLineThicknessRatio > 0.0 && maxLineThicknessRatio < 1.0,
         'maxLineThicknessRatio must be in (0, 1)',
       ),
       assert(minAspectRatio >= 1.0, 'minAspectRatio must be >= 1'),
       assert(bridgeGapRatio >= 0.0, 'bridgeGapRatio must be >= 0'),
       assert(mergeGapRatio >= 0.0, 'mergeGapRatio must be >= 0'),
       assert(mergeOffsetRatio >= 0.0, 'mergeOffsetRatio must be >= 0');

  /// Maximum length of the longer side before thresholding/morphology.
  final int maxLongSidePx;

  /// Maximum length of the longer side for the EXIF-normalized crop preview.
  final int previewMaxLongSidePx;

  /// Gaussian blur kernel size relative to the working image long side
  /// (rounded to an odd integer >= 3 when > 0).
  final double preBlurKernelRatio;

  /// Adaptive threshold neighborhood block size relative to the shorter side
  /// (clamped to an odd integer in `[11, minSide]`, or `3` for tiny images).
  final double adaptiveBlockSizeRatio;

  /// Constant subtracted from the weighted mean in `adaptiveThreshold`.
  final double adaptiveThresholdC;

  /// Minimum connected-component area retained during speckle denoising, as a
  /// fraction of total working image pixels (`width * height`).
  final double denoiseMinAreaRatio;

  /// Minimum structuring-element length and output segment length relative to
  /// the working image long side.
  final double minLineLengthRatio;

  /// Maximum line cross-section thickness relative to the working image
  /// shorter side (rejects filled blobs and thick shadows).
  final double maxLineThicknessRatio;

  /// Minimum `length / thickness` aspect ratio for accepting a line component.
  final double minAspectRatio;

  /// Small directional morphological closing kernel relative to long side to
  /// bridge tiny single-pixel breaks along a wire (0 disables).
  final double bridgeGapRatio;

  /// Maximum collinear gap when merging fragmented segments along the same
  /// axis, relative to the working image long side.
  final double mergeGapRatio;

  /// Maximum perpendicular offset when merging collinear fragments, relative
  /// to the working image shorter side.
  final double mergeOffsetRatio;

  /// Informational limit used by UI if someone crops an ultra-thin strip.
  final double maxCropAspectWarning;

  /// Computes an odd adaptive-threshold block size suitable for `width x height`.
  int resolveAdaptiveBlockSize(int width, int height) {
    final minSide = math.min(width, height);
    if (minSide <= 3) return 3;
    final raw = (minSide * adaptiveBlockSizeRatio).round();
    var k = raw < 11 ? 11 : raw;
    if (k > minSide) {
      k = minSide;
    }
    if (k.isEven) {
      k = k == minSide ? k - 1 : k + 1;
    }
    return k < 3 ? 3 : k;
  }

  /// Computes an odd Gaussian pre-blur kernel size, or 0 if disabled.
  int resolvePreBlurKernelSize(int width, int height) {
    if (preBlurKernelRatio <= 0.0) return 0;
    final longSide = math.max(width, height);
    var k = (longSide * preBlurKernelRatio).round();
    if (k < 3) k = 3;
    if (k.isEven) k += 1;
    return k;
  }

  /// Computes minimum speckle area (in working pixels) kept during denoising.
  int resolveDenoiseMinAreaPx(int width, int height) {
    if (denoiseMinAreaRatio <= 0.0) return 0;
    final area = width * height;
    return math.max(1, (area * denoiseMinAreaRatio).round());
  }

  /// Computes H/V morphological kernel length and minimum line length (in px).
  int resolveMinLineLengthPx(int width, int height) {
    final longSide = math.max(width, height);
    return math.max(9, (longSide * minLineLengthRatio).round());
  }

  /// Computes maximum accepted line thickness (in px).
  int resolveMaxLineThicknessPx(int width, int height) {
    final shortSide = math.min(width, height);
    return math.max(6, (shortSide * maxLineThicknessRatio).round());
  }

  /// Computes directional closing gap length (in px), or 0 if disabled.
  int resolveBridgeGapPx(int width, int height) {
    if (bridgeGapRatio <= 0.0) return 0;
    final longSide = math.max(width, height);
    final gap = (longSide * bridgeGapRatio).round();
    return gap >= 2 ? gap : 0;
  }

  /// Computes maximum collinear merge gap (in px).
  double resolveMergeGapPx(int width, int height) {
    final longSide = math.max(width, height);
    return longSide * mergeGapRatio;
  }

  /// Computes maximum perpendicular offset for collinear merging (in px).
  double resolveMergeOffsetPx(int width, int height) {
    final shortSide = math.min(width, height);
    return shortSide * mergeOffsetRatio;
  }
}
