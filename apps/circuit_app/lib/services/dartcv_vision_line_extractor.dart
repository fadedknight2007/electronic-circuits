import 'dart:typed_data';

import 'package:circuit_vision_native/circuit_vision_native.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import 'vision_line_extractor.dart';

/// Production [VisionLineExtractor] delegating all pixel work to
/// `packages/circuit_vision_native` (`dartcv4: 2.3.3`) off the UI thread.
class DartCvVisionLineExtractor
    implements
        VisionLineExtractor,
        DebugVisionLineExtractor,
        ModelInputVisionLineExtractor {
  DartCvVisionLineExtractor({
    this.config = const LineExtractionConfig.realPhoto(),
    VisionTimingLogger? timingLogger,
  }) : _engine = DartCvVisionEngine(
         timingLogger: timingLogger ?? (msg) => debugPrint(msg),
       );

  final LineExtractionConfig config;
  final DartCvVisionEngine _engine;

  @override
  Future<VisionPreviewImage> preparePreview(Uint8List imageBytes) async {
    try {
      final result = await _engine.preparePreview(imageBytes, config: config);
      return VisionPreviewImage(
        previewBytes: result.previewBytes,
        fullWidth: result.fullWidth,
        fullHeight: result.fullHeight,
        previewWidth: result.previewWidth,
        previewHeight: result.previewHeight,
        exifOrientation: result.exifOrientation,
        decodeMs: result.decodeMs,
      );
    } on VisionNativeException catch (e) {
      throw VisionLineException(e.persianMessage, detail: e.detail);
    } catch (e) {
      throw VisionLineException(
        'خطا در خواندن تصویر. لطفاً یک فایل JPEG یا PNG معتبر انتخاب کنید.',
        detail: e.toString(),
      );
    }
  }

  @override
  Future<VisionLineOutput> extractLines(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
  }) {
    return _runExtract(
      imageBytes,
      cropRect: cropRect,
      quarterTurns: quarterTurns,
      effectiveConfig: config,
      includeDebugMasks: false,
    );
  }

  @override
  Future<VisionLineOutput> extractLinesWithDebug(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
    bool includeDebugMasks = true,
    VisionLineTuning tuning = VisionLineTuning.defaults,
  }) {
    final effectiveConfig = config.copyWith(
      adaptiveThresholdC: tuning.adaptiveThresholdC,
      minLineLengthRatio: tuning.minLineLengthRatio,
      bridgeGapRatio: tuning.bridgeGapRatio,
      mergeGapRatio: tuning.mergeGapRatio,
    );
    return _runExtract(
      imageBytes,
      cropRect: cropRect,
      quarterTurns: quarterTurns,
      effectiveConfig: effectiveConfig,
      includeDebugMasks: includeDebugMasks,
    );
  }

  @override
  Future<LetterboxInput> prepareModelInput(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
    int inputSize = 640,
  }) async {
    try {
      return await _engine.prepareModelInput(
        imageBytes,
        cropRect: NormalizedCropRect(
          left: cropRect.left,
          top: cropRect.top,
          right: cropRect.right,
          bottom: cropRect.bottom,
        ),
        quarterTurns: quarterTurns,
        inputSize: inputSize,
      );
    } on VisionNativeException catch (e) {
      throw VisionLineException(e.persianMessage, detail: e.detail);
    } catch (e) {
      throw VisionLineException(
        'خطا در آماده‌سازی تصویر برای مدل تشخیص اجزا.',
        detail: e.toString(),
      );
    }
  }

  @override
  Future<VisionLineOutput> extractLinesMasked(
    Uint8List imageBytes, {
    VisionCropRect cropRect = VisionCropRect.full,
    int quarterTurns = 0,
    List<PixelBox> excludeBoxes = const [],
    bool includeDebugMasks = true,
    VisionLineTuning tuning = VisionLineTuning.defaults,
  }) {
    final effectiveConfig = config.copyWith(
      adaptiveThresholdC: tuning.adaptiveThresholdC,
      minLineLengthRatio: tuning.minLineLengthRatio,
      bridgeGapRatio: tuning.bridgeGapRatio,
      mergeGapRatio: tuning.mergeGapRatio,
    );
    return _runExtract(
      imageBytes,
      cropRect: cropRect,
      quarterTurns: quarterTurns,
      effectiveConfig: effectiveConfig,
      includeDebugMasks: includeDebugMasks,
      excludeBoxes: excludeBoxes,
    );
  }

  Future<VisionLineOutput> _runExtract(
    Uint8List imageBytes, {
    required VisionCropRect cropRect,
    required int quarterTurns,
    required LineExtractionConfig effectiveConfig,
    required bool includeDebugMasks,
    List<PixelBox> excludeBoxes = const [],
  }) async {
    try {
      final result = await _engine.extractLines(
        imageBytes,
        cropRect: NormalizedCropRect(
          left: cropRect.left,
          top: cropRect.top,
          right: cropRect.right,
          bottom: cropRect.bottom,
        ),
        quarterTurns: quarterTurns,
        config: effectiveConfig,
        includeDebugMasks: includeDebugMasks,
        excludeBoxes: excludeBoxes,
      );
      return VisionLineOutput(
        width: result.width,
        height: result.height,
        workWidth: result.workWidth,
        workHeight: result.workHeight,
        exifOrientation: result.exifOrientation,
        segments: result.segments,
        overlayImageBytes: result.overlayImageBytes,
        binaryMaskPng: result.binaryMaskPng,
        morphMaskPng: result.morphMaskPng,
        timings: VisionLineTimings(
          decodeMs: result.timings.decodeMs,
          rotateCropMs: result.timings.rotateCropMs,
          downscaleMs: result.timings.downscaleMs,
          thresholdMorphMs: result.timings.thresholdMorphMs,
          extractSegmentsMs: result.timings.extractSegmentsMs,
          totalMs: result.timings.totalMs,
        ),
      );
    } on VisionNativeException catch (e) {
      throw VisionLineException(e.persianMessage, detail: e.detail);
    } catch (e) {
      throw VisionLineException(
        'خطا در پردازش تصویر و استخراج خطوط مدار.',
        detail: e.toString(),
      );
    }
  }
}
