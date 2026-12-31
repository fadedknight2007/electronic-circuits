import 'dart:async' show unawaited;
import 'dart:typed_data';

import 'package:circuit_core/circuit_core.dart';
import 'package:circuit_vision/circuit_vision.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../services/dartcv_vision_line_extractor.dart';
import '../services/vision_image_picker.dart';
import '../services/vision_line_extractor.dart';
import '../utils/typography.dart';
import '../vision/circuit_detector.dart';
import '../vision/onnx_circuit_detector.dart';
import '../vision/yolox_circuit_decoder.dart';
import '../widgets/error_banner.dart';
import '../widgets/vision_crop_editor.dart';
import '../widgets/vision_segment_debug_overlay.dart';
import 'vision_review_screen.dart';

/// V2b/V2c screen: pick JPEG/PNG image (Android: camera + gallery; Windows: file),
/// crop and rotate by 90° steps, run on-device YOLOX-Nano circuit detection +
/// masked H/V wire extraction off the UI thread, inspect the preview overlay,
/// and proceed to [VisionReviewScreen] (`V2a`) to return a confirmed [Schematic].
class VisionLineScanScreen extends StatefulWidget {
  const VisionLineScanScreen({
    super.key,
    this.extractor,
    this.imagePicker,
    this.detector,
    this.isAndroidOverride,
    this.enableOnDeviceDetection = true,
  });

  final VisionLineExtractor? extractor;
  final VisionImagePicker? imagePicker;

  /// Optional injected detector (widget tests pass a fast fake without ORT).
  final CircuitDetector? detector;

  /// Optional test hook to verify Android vs Windows button visibility.
  final bool? isAndroidOverride;

  /// Enables on-device V2c YOLOX detection before masked wire extraction.
  final bool enableOnDeviceDetection;

  @override
  State<VisionLineScanScreen> createState() => _VisionLineScanScreenState();
}

class _VisionLineScanScreenState extends State<VisionLineScanScreen> {
  static const String _captureHint =
      'مستقیم از بالا عکس بگیرید، نور یکنواخت باشد و کل مدار در کادر باشد.';

  late final VisionLineExtractor _extractor;
  late final VisionImagePicker _imagePicker;
  CircuitDetector? _ownedDetector;

  PickedVisionImage? _picked;
  VisionPreviewImage? _preview;
  VisionLineOutput? _output;
  DecodedCircuitDetections? _decoded;
  VisionInput? _visionInput;
  Uint8List? _uprightPngBytes;
  int? _onnxMs;
  int? _decodeMs;
  String? _detectorWarning;
  String? _detectorErrorDetail;
  bool _showDetectorErrorDetails = false;

  int _quarterTurns = 0;
  VisionCropRect _cropRect = VisionCropRect.full;
  VisionPreviewMode _previewMode = VisionPreviewMode.finalLines;
  VisionLineTuning _tuning = VisionLineTuning.defaults;
  bool _showOverlaySegments = true;
  bool _showDetections = true;
  bool _showTimings = false;
  bool _busy = false;
  String? _busyMessage;
  String? _errorMessage;

  bool get _isAndroid =>
      widget.isAndroidOverride ??
      defaultTargetPlatform == TargetPlatform.android;

  CircuitDetector _getOrCreateDetector() {
    if (widget.detector != null) return widget.detector!;
    return _ownedDetector ??= OnnxCircuitDetector();
  }

  @override
  void initState() {
    super.initState();
    _extractor = widget.extractor ?? DartCvVisionLineExtractor();
    _imagePicker = widget.imagePicker ?? PlatformVisionImagePicker();
  }

  @override
  void dispose() {
    final owned = _ownedDetector;
    _ownedDetector = null;
    if (owned != null) {
      unawaited(owned.dispose());
    }
    super.dispose();
  }

  Future<void> _pickImage(VisionImagePickSource source) async {
    setState(() {
      _busy = true;
      _busyMessage = 'در حال بارگذاری تصویر…';
      _errorMessage = null;
    });
    try {
      final picked = await _imagePicker.pick(source);
      if (!mounted) return;
      if (picked == null) {
        setState(() {
          _busy = false;
          _busyMessage = null;
        });
        return;
      }
      final preview = await _extractor.preparePreview(picked.bytes);
      if (!mounted) return;
      setState(() {
        _picked = picked;
        _preview = preview;
        _output = null;
        _decoded = null;
        _visionInput = null;
        _uprightPngBytes = null;
        _onnxMs = null;
        _decodeMs = null;
        _detectorWarning = null;
        _detectorErrorDetail = null;
        _showDetectorErrorDetails = false;
        _quarterTurns = 0;
        _cropRect = VisionCropRect.full;
        _busy = false;
        _busyMessage = null;
        _errorMessage = null;
      });
    } on VisionLineException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyMessage = null;
        _errorMessage = e.persianMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyMessage = null;
        _errorMessage = 'خطا در خواندن فایل تصویر.';
      });
    }
  }

  Future<void> _extractLines({
    bool resetPreviewMode = true,
    bool reuseDetections = false,
  }) async {
    final picked = _picked;
    if (picked == null) return;
    setState(() {
      _busy = true;
      _busyMessage = reuseDetections
          ? 'در حال استخراج مجدد خطوط سیم…'
          : 'در حال تشخیص اجزا و استخراج خطوط مدار…';
      _errorMessage = null;
      if (!reuseDetections) {
        _detectorWarning = null;
        _detectorErrorDetail = null;
        _showDetectorErrorDetails = false;
      }
    });
    try {
      final extractor = _extractor;
      DecodedCircuitDetections? decoded = reuseDetections ? _decoded : null;
      Uint8List? uprightPngBytes = reuseDetections ? _uprightPngBytes : null;
      int? onnxMs = reuseDetections ? _onnxMs : null;
      int? decodeMs = reuseDetections ? _decodeMs : null;
      String? detectorWarning = reuseDetections ? _detectorWarning : null;
      String? detectorErrorDetail = reuseDetections
          ? _detectorErrorDetail
          : null;

      // V2c on-device detection when supported by extractor.
      final canDetect =
          widget.enableOnDeviceDetection &&
          extractor is ModelInputVisionLineExtractor;
      if (canDetect && !reuseDetections) {
        try {
          final modelExtractor = extractor as ModelInputVisionLineExtractor;
          final modelInput = await modelExtractor.prepareModelInput(
            picked.bytes,
            cropRect: _cropRect,
            quarterTurns: _quarterTurns,
            inputSize: 640,
          );
          final run = await _getOrCreateDetector().detect(
            modelInput,
            confThreshold: YoloxCircuitDecoder.defaultConfThreshold,
          );
          decoded = run.decoded;
          uprightPngBytes = modelInput.uprightPngBytes;
          onnxMs = run.onnxMs;
          decodeMs = run.decodeMs;
        } catch (e) {
          decoded = null;
          uprightPngBytes = null;
          onnxMs = null;
          decodeMs = null;
          detectorWarning =
              'تشخیص خودکار اجزا انجام نشد؛ نمایش فقط خطوط سیم (V2b) فعال شد.';
          detectorErrorDetail = e is CircuitDetectorException
              ? e.technicalSummary
              : CircuitDetectorException.formatCause(e);
          debugPrint('[V2c fallback] $detectorErrorDetail');
        }
      }

      final VisionLineOutput output;
      if (extractor is ModelInputVisionLineExtractor) {
        final modelExtractor = extractor as ModelInputVisionLineExtractor;
        output = await modelExtractor.extractLinesMasked(
          picked.bytes,
          cropRect: _cropRect,
          quarterTurns: _quarterTurns,
          excludeBoxes: decoded?.excludeBoxes ?? const [],
          includeDebugMasks: true,
          tuning: _tuning,
        );
      } else if (extractor is DebugVisionLineExtractor) {
        final debugExtractor = extractor as DebugVisionLineExtractor;
        output = await debugExtractor.extractLinesWithDebug(
          picked.bytes,
          cropRect: _cropRect,
          quarterTurns: _quarterTurns,
          includeDebugMasks: true,
          tuning: _tuning,
        );
      } else {
        output = await extractor.extractLines(
          picked.bytes,
          cropRect: _cropRect,
          quarterTurns: _quarterTurns,
        );
      }

      final VisionInput? builtInput = decoded?.toVisionInput(
        width: output.width,
        height: output.height,
        segments: output.segments,
      );

      if (!mounted) return;
      setState(() {
        _output = output;
        _decoded = decoded;
        _visionInput = builtInput;
        _uprightPngBytes = uprightPngBytes ?? output.overlayImageBytes;
        _onnxMs = onnxMs;
        _decodeMs = decodeMs;
        _detectorWarning = detectorWarning;
        _detectorErrorDetail = detectorErrorDetail;
        if (resetPreviewMode) {
          _previewMode = VisionPreviewMode.finalLines;
          _showOverlaySegments = true;
          _showDetections = true;
        }
        _busy = false;
        _busyMessage = null;
        _errorMessage = null;
      });
    } on VisionLineException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyMessage = null;
        _errorMessage = e.persianMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyMessage = null;
        _errorMessage = 'خطا در پردازش تصویر و استخراج خطوط مدار.';
      });
    }
  }

  Future<void> _openVisionReview() async {
    final input = _visionInput;
    if (input == null) return;
    final png = _uprightPngBytes ?? _output?.overlayImageBytes;
    final confirmed = await Navigator.of(context).push<Schematic>(
      MaterialPageRoute(
        builder: (_) => VisionReviewScreen(
          initialInput: input,
          sourceImage: png != null ? MemoryImage(png) : null,
        ),
      ),
    );
    if (!mounted || confirmed == null) return;
    Navigator.of(context).pop<Schematic>(confirmed);
  }

  void _rotate90() {
    setState(() {
      _quarterTurns = (_quarterTurns + 1) % 4;
      _cropRect = VisionCropRect.full;
    });
  }

  void _resetCrop() {
    setState(() {
      _cropRect = VisionCropRect.full;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Flexible(
              child: Text(
                'اسکن تصویر مدار',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: colorScheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'آزمایشی V2c',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onTertiaryContainer,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (_preview != null && !_busy)
            IconButton(
              tooltip: 'انتخاب تصویر جدید',
              icon: const Icon(Icons.add_photo_alternate_outlined),
              onPressed: () => setState(() {
                _picked = null;
                _preview = null;
                _output = null;
                _decoded = null;
                _visionInput = null;
                _uprightPngBytes = null;
                _detectorWarning = null;
                _detectorErrorDetail = null;
                _showDetectorErrorDetails = false;
                _errorMessage = null;
              }),
            ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Capture hint banner (shown before results so small phones have room).
              if (_output == null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colorScheme.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.center_focus_strong_rounded,
                        size: 18,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _captureHint,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 10),
                ErrorBanner(title: 'خطای تصویر', message: _errorMessage!),
              ],
              if (_detectorWarning != null) ...[
                const SizedBox(height: 8),
                _buildDetectorWarningBanner(colorScheme),
              ],
              const SizedBox(height: 10),
              Expanded(child: _buildStageContent(colorScheme)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetectorWarningBanner(ColorScheme colorScheme) {
    final detail = _detectorErrorDetail;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.error.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: colorScheme.error,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'هشدار تشخیص خودکار',
                  style: TextStyle(
                    color: colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _detectorWarning!,
            style: TextStyle(
              color: colorScheme.onErrorContainer,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          if (detail != null && detail.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            InkWell(
              key: const Key('vision_detector_error_toggle'),
              borderRadius: BorderRadius.circular(6),
              onTap: () => setState(
                () => _showDetectorErrorDetails = !_showDetectorErrorDetails,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _showDetectorErrorDetails
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                      color: colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'جزئیات فنی خطا',
                      style: TextStyle(
                        color: colorScheme.onErrorContainer,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showDetectorErrorDetails) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 84),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colorScheme.surface.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: colorScheme.error.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: SelectableText(
                            detail,
                            key: const Key('vision_detector_error_detail_text'),
                            style: engineeringTextStyle(
                              fontSize: 11,
                              color: colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      key: const Key('vision_copy_detector_error_button'),
                      tooltip: 'کپی جزئیات خطا',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      icon: Icon(
                        Icons.copy_rounded,
                        size: 16,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: detail));
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('جزئیات خطا کپی شد.'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildStageContent(ColorScheme colorScheme) {
    if (_busy) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 14),
            Text(
              _busyMessage ?? 'در حال پردازش…',
              style: TextStyle(
                fontSize: 13.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    if (_output != null) {
      return _buildOverlayStage(_output!, colorScheme);
    }

    if (_preview != null) {
      return _buildCropStage(_preview!, colorScheme);
    }

    return _buildPickerStage(colorScheme);
  }

  Widget _buildPickerStage(ColorScheme colorScheme) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colorScheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.document_scanner_outlined,
                  size: 48,
                  color: colorScheme.primary,
                ),
                const SizedBox(height: 12),
                const Text(
                  'انتخاب تصویر مدار',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'فقط فایل‌های JPEG و PNG پشتیبانی می‌شوند. '
                  'پردازش کاملاً آفلاین و روی دستگاه انجام می‌شود.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 18),
                if (_isAndroid) ...[
                  FilledButton.icon(
                    key: const Key('vision_pick_camera_button'),
                    onPressed: () => _pickImage(VisionImagePickSource.camera),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('عکس با دوربین'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const Key('vision_pick_gallery_button'),
                    onPressed: () => _pickImage(VisionImagePickSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('انتخاب از گالری'),
                  ),
                ] else
                  FilledButton.icon(
                    key: const Key('vision_pick_file_button'),
                    onPressed: () => _pickImage(VisionImagePickSource.file),
                    icon: const Icon(Icons.folder_open_outlined),
                    label: const Text('انتخاب فایل تصویر'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCropStage(VisionPreviewImage preview, ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: VisionCropEditor(
            previewBytes: preview.previewBytes,
            previewWidth: preview.previewWidth,
            previewHeight: preview.previewHeight,
            quarterTurns: _quarterTurns,
            cropRect: _cropRect,
            onCropChanged: (rect) => setState(() => _cropRect = rect),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('vision_rotate_90_button'),
                  onPressed: _rotate90,
                  icon: const Icon(
                    Icons.rotate_90_degrees_cw_rounded,
                    size: 18,
                  ),
                  label: const Text('چرخش ۹۰°'),
                ),
                TextButton.icon(
                  key: const Key('vision_reset_crop_button'),
                  onPressed: _resetCrop,
                  icon: const Icon(Icons.crop_free_rounded, size: 18),
                  label: const Text('بازنشانی کادر'),
                ),
              ],
            ),
            FilledButton.icon(
              key: const Key('vision_extract_lines_button'),
              onPressed: _extractLines,
              icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
              label: const Text('استخراج خطوط'),
            ),
          ],
        ),
      ],
    );
  }

  void _resetTuning() {
    setState(() => _tuning = VisionLineTuning.defaults);
    _extractLines(resetPreviewMode: false, reuseDetections: _decoded != null);
  }

  Widget _buildPreviewModeToggle() {
    const modes = <(VisionPreviewMode, String)>[
      (VisionPreviewMode.original, 'اصلی'),
      (VisionPreviewMode.binary, 'باینری'),
      (VisionPreviewMode.morphology, 'مورفولوژی'),
      (VisionPreviewMode.finalLines, 'خطوط نهایی'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (mode, label) in modes)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(
                key: Key('vision_preview_mode_${mode.name}'),
                label: Text(label, style: const TextStyle(fontSize: 12)),
                selected: _previewMode == mode,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _previewMode = mode),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTuningControls(ColorScheme colorScheme) {
    return Material(
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const Key('vision_tuning_expansion_tile'),
          dense: true,
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          leading: Icon(
            Icons.tune_rounded,
            size: 18,
            color: colorScheme.primary,
          ),
          title: const Text(
            'تنظیمات تشخیص خطوط',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 145),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSliderRow(
                      sliderKey: const Key('vision_slider_threshold_c'),
                      label: 'حساسیت نور',
                      valueLabel: _tuning.adaptiveThresholdC.toStringAsFixed(1),
                      value: _tuning.adaptiveThresholdC,
                      min: 2.0,
                      max: 20.0,
                      divisions: 36,
                      onChanged: (v) => setState(
                        () => _tuning = _tuning.copyWith(adaptiveThresholdC: v),
                      ),
                      onChangeEnd: (_) => _extractLines(
                        resetPreviewMode: false,
                        reuseDetections: _decoded != null,
                      ),
                    ),
                    _buildSliderRow(
                      sliderKey: const Key('vision_slider_min_length'),
                      label: 'حداقل طول خط',
                      valueLabel:
                          '${(_tuning.minLineLengthRatio * 100).toStringAsFixed(1)}%',
                      value: _tuning.minLineLengthRatio,
                      min: 0.015,
                      max: 0.09,
                      divisions: 30,
                      onChanged: (v) => setState(
                        () => _tuning = _tuning.copyWith(minLineLengthRatio: v),
                      ),
                      onChangeEnd: (_) => _extractLines(
                        resetPreviewMode: false,
                        reuseDetections: _decoded != null,
                      ),
                    ),
                    _buildSliderRow(
                      sliderKey: const Key('vision_slider_bridge_gap'),
                      label: 'اتصال قطعات شکسته',
                      valueLabel:
                          '${(_tuning.bridgeGapRatio * 100).toStringAsFixed(2)}%',
                      value: _tuning.bridgeGapRatio,
                      min: 0.0,
                      max: 0.02,
                      divisions: 20,
                      onChanged: (v) => setState(
                        () => _tuning = _tuning.copyWith(bridgeGapRatio: v),
                      ),
                      onChangeEnd: (_) => _extractLines(
                        resetPreviewMode: false,
                        reuseDetections: _decoded != null,
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        key: const Key('vision_reset_tuning_button'),
                        onPressed: _resetTuning,
                        icon: const Icon(Icons.restart_alt_rounded, size: 17),
                        label: const Text(
                          'بازنشانی',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSliderRow({
    required Key sliderKey,
    required String label,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 12)),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                valueLabel,
                style: engineeringTextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            key: sliderKey,
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ),
      ],
    );
  }

  Widget _buildOverlayStage(VisionLineOutput output, ColorScheme colorScheme) {
    final decoded = _decoded;
    final horizontalCount = output.segments
        .where((s) => (s.p2.x - s.p1.x).abs() >= (s.p2.y - s.p1.y).abs())
        .length;
    final verticalCount = output.segments.length - horizontalCount;
    final totalDetectMs = (_onnxMs ?? 0) + (_decodeMs ?? 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPreviewModeToggle(),
        const SizedBox(height: 8),
        Expanded(
          child: VisionSegmentDebugOverlay(
            output: output,
            showSegments: _showOverlaySegments,
            previewMode: _previewMode,
            detections: decoded?.detections ?? const [],
            showDetections: _showDetections,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    decoded != null
                        ? 'اجزا: ${decoded.components.length} • '
                              'گره: ${decoded.junctions.length} • '
                              'متن: ${decoded.texts.length} • '
                              'سیم: ${output.segments.length}'
                        : 'خطوط استخراج‌شده: ${output.segments.length} '
                              '(افقی: $horizontalCount، عمودی: $verticalCount)',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (decoded != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('اجزا', style: TextStyle(fontSize: 11.5)),
                            Switch(
                              key: const Key('vision_toggle_detections_switch'),
                              value: _showDetections,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              onChanged:
                                  _previewMode == VisionPreviewMode.finalLines
                                  ? (v) => setState(() => _showDetections = v)
                                  : null,
                            ),
                          ],
                        ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('خطوط', style: TextStyle(fontSize: 11.5)),
                          Switch(
                            key: const Key('vision_toggle_overlay_switch'),
                            value: _showOverlaySegments,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onChanged:
                                _previewMode == VisionPreviewMode.finalLines
                                ? (v) =>
                                      setState(() => _showOverlaySegments = v)
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      decoded != null
                          ? 'تشخیص آفلاین V2c آماده است؛ مقادیر المان‌ها در صفحهٔ بازبینی وارد می‌شوند.'
                          : _detectorWarning != null
                          ? 'تشخیص خودکار اجزا انجام نشد و حالت فقط خطوط سیم (V2b) فعال شد.'
                          : 'در نسخهٔ خط‌محور فقط خطوط سیم استخراج می‌شوند؛ تشخیص خودکار اجزا در نسخه V2c فعال است.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: () =>
                        setState(() => _showTimings = !_showTimings),
                    child: Text(
                      decoded != null
                          ? '$totalDetectMs + ${output.timings.totalMs} ms'
                          : '${output.timings.totalMs} ms',
                      style: engineeringTextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (_showTimings) ...[
                const SizedBox(height: 4),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    decoded != null
                        ? 'detect=${_onnxMs ?? 0}ms  decode=${_decodeMs ?? 0}ms  '
                              'wires=${output.timings.totalMs}ms  '
                              'compNMS=-${decoded.suppressedByComponentNms}  '
                              'work=${output.workWidth}×${output.workHeight}'
                        : 'EXIF=${output.exifOrientation}  •  '
                              'work=${output.workWidth}×${output.workHeight}  •  '
                              'decode=${output.timings.decodeMs}ms  '
                              'crop/rot=${output.timings.rotateCropMs}ms  '
                              'scale=${output.timings.downscaleMs}ms  '
                              'morph=${output.timings.thresholdMorphMs}ms  '
                              'extract=${output.timings.extractSegmentsMs}ms',
                    style: engineeringTextStyle(
                      fontSize: 10,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        _buildTuningControls(colorScheme),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  key: const Key('vision_back_to_crop_button'),
                  onPressed: () => setState(() {
                    _output = null;
                    _detectorWarning = null;
                    _detectorErrorDetail = null;
                    _showDetectorErrorDetails = false;
                  }),
                  icon: const Icon(Icons.crop_rounded, size: 17),
                  label: const Text('بازگشت به برش'),
                ),
                OutlinedButton.icon(
                  key: const Key('vision_new_image_button'),
                  onPressed: () => setState(() {
                    _picked = null;
                    _preview = null;
                    _output = null;
                    _decoded = null;
                    _visionInput = null;
                    _uprightPngBytes = null;
                    _detectorWarning = null;
                    _detectorErrorDetail = null;
                    _showDetectorErrorDetails = false;
                    _errorMessage = null;
                  }),
                  icon: const Icon(Icons.add_photo_alternate_outlined, size: 17),
                  label: const Text('تصویر جدید'),
                ),
              ],
            ),
            if (_visionInput != null)
              FilledButton.icon(
                key: const Key('vision_open_review_button'),
                onPressed: _openVisionReview,
                icon: const Icon(Icons.fact_check_outlined, size: 18),
                label: const Text('بازبینی و ورود به ویرایشگر'),
              ),
          ],
        ),
      ],
    );
  }
}
