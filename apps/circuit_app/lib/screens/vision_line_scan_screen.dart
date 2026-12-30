import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../services/dartcv_vision_line_extractor.dart';
import '../services/vision_image_picker.dart';
import '../services/vision_line_extractor.dart';
import '../utils/typography.dart';
import '../widgets/error_banner.dart';
import '../widgets/vision_crop_editor.dart';
import '../widgets/vision_segment_debug_overlay.dart';

/// V2b screen: pick JPEG/PNG image (Android: camera + gallery; Windows: file),
/// crop and rotate by 90° steps, extract H/V line segments off the UI thread,
/// and inspect the debug segment overlay (no components created in V2b).
class VisionLineScanScreen extends StatefulWidget {
  const VisionLineScanScreen({
    super.key,
    this.extractor,
    this.imagePicker,
    this.isAndroidOverride,
  });

  final VisionLineExtractor? extractor;
  final VisionImagePicker? imagePicker;

  /// Optional test hook to verify Android vs Windows button visibility.
  final bool? isAndroidOverride;

  @override
  State<VisionLineScanScreen> createState() => _VisionLineScanScreenState();
}

class _VisionLineScanScreenState extends State<VisionLineScanScreen> {
  static const String _captureHint =
      'مستقیم از بالا عکس بگیرید، نور یکنواخت باشد و کل مدار در کادر باشد.';

  late final VisionLineExtractor _extractor;
  late final VisionImagePicker _imagePicker;

  PickedVisionImage? _picked;
  VisionPreviewImage? _preview;
  VisionLineOutput? _output;

  int _quarterTurns = 0;
  VisionCropRect _cropRect = VisionCropRect.full;
  VisionPreviewMode _previewMode = VisionPreviewMode.finalLines;
  VisionLineTuning _tuning = VisionLineTuning.defaults;
  bool _showOverlaySegments = true;
  bool _showTimings = false;
  bool _busy = false;
  String? _busyMessage;
  String? _errorMessage;

  bool get _isAndroid =>
      widget.isAndroidOverride ??
      defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    _extractor = widget.extractor ?? DartCvVisionLineExtractor();
    _imagePicker = widget.imagePicker ?? PlatformVisionImagePicker();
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

  Future<void> _extractLines({bool resetPreviewMode = true}) async {
    final picked = _picked;
    if (picked == null) return;
    setState(() {
      _busy = true;
      _busyMessage = 'در حال پردازش تصویر و استخراج خطوط…';
      _errorMessage = null;
    });
    try {
      final VisionLineOutput output;
      final extractor = _extractor;
      if (extractor is DebugVisionLineExtractor) {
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
      if (!mounted) return;
      setState(() {
        _output = output;
        if (resetPreviewMode) {
          _previewMode = VisionPreviewMode.finalLines;
          _showOverlaySegments = true;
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
        title: const Text(
          'اسکن تصویر و استخراج خطوط (V2b)',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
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
              // Capture hint banner.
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
              const SizedBox(height: 10),
              Expanded(child: _buildStageContent(colorScheme)),
            ],
          ),
        ),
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
    _extractLines(resetPreviewMode: false);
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
                      onChangeEnd: (_) =>
                          _extractLines(resetPreviewMode: false),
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
                      onChangeEnd: (_) =>
                          _extractLines(resetPreviewMode: false),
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
                      onChangeEnd: (_) =>
                          _extractLines(resetPreviewMode: false),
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
    final horizontalCount = output.segments
        .where((s) => (s.p2.x - s.p1.x).abs() >= (s.p2.y - s.p1.y).abs())
        .length;
    final verticalCount = output.segments.length - horizontalCount;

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
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    'خطوط استخراج‌شده: ${output.segments.length} '
                    '(افقی: $horizontalCount، عمودی: $verticalCount)',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('نمایش خطوط', style: TextStyle(fontSize: 12)),
                      const SizedBox(width: 4),
                      Switch(
                        key: const Key('vision_toggle_overlay_switch'),
                        value: _showOverlaySegments,
                        onChanged: _previewMode == VisionPreviewMode.finalLines
                            ? (v) => setState(() => _showOverlaySegments = v)
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'در نسخه V2b فقط خطوط سیم استخراج می‌شوند؛ بازسازی خودکار مدار در نسخه V2c اضافه خواهد شد.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        setState(() => _showTimings = !_showTimings),
                    child: Text(
                      '${output.timings.totalMs} ms',
                      style: engineeringTextStyle(
                        fontSize: 11.5,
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
                    'EXIF=${output.exifOrientation}  •  '
                    'work=${output.workWidth}×${output.workHeight}  •  '
                    'decode=${output.timings.decodeMs}ms  '
                    'crop/rot=${output.timings.rotateCropMs}ms  '
                    'scale=${output.timings.downscaleMs}ms  '
                    'morph=${output.timings.thresholdMorphMs}ms  '
                    'extract=${output.timings.extractSegmentsMs}ms',
                    style: engineeringTextStyle(
                      fontSize: 10.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        _buildTuningControls(colorScheme),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.end,
          children: [
            OutlinedButton.icon(
              key: const Key('vision_back_to_crop_button'),
              onPressed: () => setState(() => _output = null),
              icon: const Icon(Icons.crop_rounded, size: 18),
              label: const Text('بازگشت به برش'),
            ),
            FilledButton.icon(
              key: const Key('vision_new_image_button'),
              onPressed: () => setState(() {
                _picked = null;
                _preview = null;
                _output = null;
                _errorMessage = null;
              }),
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: const Text('تصویر جدید'),
            ),
          ],
        ),
      ],
    );
  }
}
