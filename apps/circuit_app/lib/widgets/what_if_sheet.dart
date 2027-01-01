import 'package:circuit_core/circuit_core.dart' as core;
import 'package:material_ui/material_ui.dart';

import '../state/circuit_analysis.dart';
import '../state/what_if.dart';
import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/numeric_input.dart';
import '../utils/typography.dart';
import 'error_banner.dart';

/// Opens the non-destructive What-If (Before & After Comparison) view.
///
/// Returns the modified [core.Schematic] only when the user explicitly taps
/// «اعمال تغییرات به مدار». Cancelling or dismissing returns `null` without
/// mutating the caller's schematic.
Future<core.Schematic?> showWhatIfComparison(
  BuildContext context, {
  required core.Schematic baselineSchematic,
  required CircuitAnalysisResult baselineAnalysis,
}) {
  final isWide = MediaQuery.sizeOf(context).width >= 840;
  if (isWide) {
    return showDialog<core.Schematic>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980, maxHeight: 780),
          child: _WhatIfComparisonContent(
            baselineSchematic: baselineSchematic,
            baselineAnalysis: baselineAnalysis,
            isDialog: true,
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<core.Schematic>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
    ),
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.92,
        child: _WhatIfComparisonContent(
          baselineSchematic: baselineSchematic,
          baselineAnalysis: baselineAnalysis,
          isDialog: false,
        ),
      ),
    ),
  );
}

class _WhatIfComparisonContent extends StatefulWidget {
  const _WhatIfComparisonContent({
    required this.baselineSchematic,
    required this.baselineAnalysis,
    required this.isDialog,
  });

  final core.Schematic baselineSchematic;
  final CircuitAnalysisResult baselineAnalysis;
  final bool isDialog;

  @override
  State<_WhatIfComparisonContent> createState() =>
      _WhatIfComparisonContentState();
}

class _WhatIfComparisonContentState extends State<_WhatIfComparisonContent> {
  late final List<core.SchematicPart> _editableParts;
  late final Map<String, double> _baselineValues;
  late final Map<String, double> _values;
  late final Map<String, String?> _fieldErrors;
  late final Map<String, TextEditingController> _controllers;

  late String _selectedPartId;
  late CircuitAnalysisResult _modifiedAnalysis;
  WhatIfComparison? _lastValidComparison;
  AcWhatIfComparison? _lastValidAcComparison;

  bool get _isAc => widget.baselineAnalysis.mode == AnalysisMode.ac;

  @override
  void initState() {
    super.initState();
    _editableParts = _isAc
        ? [
            for (final part in widget.baselineSchematic.parts)
              if (acWhatIfBaselineScalar(part) != null) part,
          ]
        : [
            for (final part in widget.baselineSchematic.parts)
              if (part.type != core.PartType.gnd && part.value != null) part,
          ];
    _baselineValues = {
      for (final part in _editableParts)
        part.id: _isAc ? acWhatIfBaselineScalar(part)! : part.value!,
    };
    _values = Map<String, double>.from(_baselineValues);
    _fieldErrors = {};
    _controllers = {
      for (final part in _editableParts)
        part.id: TextEditingController(
          text: _formatInputValue(_baselineValues[part.id]!),
        ),
    };
    _selectedPartId = _editableParts.first.id;
    _modifiedAnalysis = widget.baselineAnalysis;
    if (_isAc && widget.baselineAnalysis.acSolution != null) {
      _lastValidAcComparison = AcWhatIfComparison.fromResults(
        baseline: widget.baselineAnalysis,
        modified: widget.baselineAnalysis,
      );
    } else if (widget.baselineAnalysis.isValid &&
        widget.baselineAnalysis.solution != null) {
      _lastValidComparison = WhatIfComparison.fromResults(
        baseline: widget.baselineAnalysis,
        modified: widget.baselineAnalysis,
      );
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  core.SchematicPart get _selectedPart =>
      _editableParts.firstWhere((p) => p.id == _selectedPartId);

  bool get _hasValidationErrors =>
      _fieldErrors.values.any((err) => err != null);

  bool get _hasChanges => _isAc
      ? hasAcWhatIfChanges(widget.baselineSchematic, _values)
      : hasWhatIfChanges(widget.baselineSchematic, _values);

  bool get _canApply => _hasChanges && !_hasValidationErrors;

  String _formatInputValue(double value) {
    final cleaned = cleanZero(value);
    if (cleaned == 0.0) return '0';
    if (cleaned == cleaned.roundToDouble() && cleaned.abs() < 1e9) {
      return cleaned.round().toString();
    }
    if (cleaned.abs() >= 1e7 || cleaned.abs() < 1e-4) {
      return cleaned.toStringAsExponential(3);
    }
    var text = cleaned.toStringAsPrecision(5);
    if (text.contains('.') && !text.contains('e') && !text.contains('E')) {
      text = text.replaceFirst(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text == '-0' ? '0' : text;
  }

  void _reanalyze() {
    final modifiedSchematic = _isAc
        ? applyAcWhatIfOverrides(widget.baselineSchematic, _values)
        : applyWhatIfOverrides(widget.baselineSchematic, _values);
    final analysis = CircuitAnalysisResult.analyze(modifiedSchematic);
    _modifiedAnalysis = analysis;
    if (_isAc) {
      if (analysis.isValid &&
          analysis.acSolution != null &&
          widget.baselineAnalysis.acSolution != null) {
        _lastValidAcComparison = AcWhatIfComparison.fromResults(
          baseline: widget.baselineAnalysis,
          modified: analysis,
        );
      }
      return;
    }
    if (analysis.isValid &&
        analysis.solution != null &&
        widget.baselineAnalysis.isValid &&
        widget.baselineAnalysis.solution != null) {
      _lastValidComparison = WhatIfComparison.fromResults(
        baseline: widget.baselineAnalysis,
        modified: analysis,
      );
    }
  }

  void _onSliderChanged(core.SchematicPart part, double logScale) {
    final baseVal = _baselineValues[part.id]!;
    final nextVal = valueFromWhatIfSlider(baseVal, logScale);
    final formatted = _formatInputValue(nextVal);
    setState(() {
      _values[part.id] = nextVal;
      _fieldErrors[part.id] = null;
      final ctrl = _controllers[part.id]!;
      ctrl.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
      if (!_hasValidationErrors) {
        _reanalyze();
      }
    });
  }

  void _onTextChanged(core.SchematicPart part, String raw) {
    final normalized = normalizeNumericInput(raw);
    final check = _isAc
        ? validateAcWhatIfInput(part, normalized)
        : validateWhatIfInput(part.type, normalized);
    setState(() {
      if (check.error != null) {
        // Keep the last valid numeric result and mark this field invalid.
        _fieldErrors[part.id] = check.error;
      } else {
        _fieldErrors[part.id] = null;
        _values[part.id] = check.value!;
        if (!_hasValidationErrors) {
          _reanalyze();
        }
      }
    });
  }

  void _resetAll() {
    setState(() {
      for (final part in _editableParts) {
        final baseVal = _baselineValues[part.id]!;
        _values[part.id] = baseVal;
        _fieldErrors[part.id] = null;
        final formatted = _formatInputValue(baseVal);
        _controllers[part.id]!.value = TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: formatted.length),
        );
      }
      _reanalyze();
    });
  }

  void _resetPart(core.SchematicPart part) {
    final baseVal = _baselineValues[part.id]!;
    final formatted = _formatInputValue(baseVal);
    setState(() {
      _values[part.id] = baseVal;
      _fieldErrors[part.id] = null;
      _controllers[part.id]!.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
      if (!_hasValidationErrors) {
        _reanalyze();
      }
    });
  }

  void _apply() {
    if (!_canApply) return;
    final updated = _isAc
        ? applyAcWhatIfOverrides(widget.baselineSchematic, _values)
        : applyWhatIfOverrides(widget.baselineSchematic, _values);
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final canReset = _hasChanges || _hasValidationErrors;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: colorScheme.surface,
        child: Column(
          children: [
            // Header
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                widget.isDialog ? 14 : 4,
                16,
                10,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.compare_arrows_rounded,
                    color: colorScheme.primary,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'مقایسه (قبل و بعد) — چه می‌شود اگر؟',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: canReset ? _resetAll : null,
                    icon: const Icon(Icons.restart_alt_rounded, size: 18),
                    label: const Text('بازگردانی همه'),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colorScheme.outlineVariant),
            // Body
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final useSplit = constraints.maxWidth >= 760;
                  if (useSplit) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 320,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(14),
                            child: _buildParameterEditor(context),
                          ),
                        ),
                        VerticalDivider(
                          width: 1,
                          color: colorScheme.outlineVariant,
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(14),
                            child: _buildComparisonBody(context),
                          ),
                        ),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      if (_lastValidComparison != null)
                        _KeyChangesStrip(comparison: _lastValidComparison!),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildParameterEditor(context),
                              const SizedBox(height: 16),
                              Divider(
                                height: 1,
                                color: colorScheme.outlineVariant,
                              ),
                              const SizedBox(height: 14),
                              _buildComparisonBody(context),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            // Footer actions
            Divider(height: 1, color: colorScheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _hasValidationErrors
                        ? 'مقدار نامعتبر وجود دارد؛ آخرین نتیجه معتبر نمایش داده می‌شود.'
                        : _hasChanges
                        ? 'تغییرات فقط در پیش‌نمایش هستند و مدار اصلی تغییر نکرده است.'
                        : 'برای مشاهده اثر تغییرات، مقدار یکی از المان‌ها را تغییر دهید.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: _hasValidationErrors
                          ? colorScheme.error
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('بستن'),
                      ),
                      FilledButton.icon(
                        onPressed: _canApply ? _apply : null,
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('اعمال تغییرات به مدار'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildParameterEditor(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final part = _selectedPart;
    final baseVal = _baselineValues[part.id]!;
    final currentVal = _values[part.id]!;
    final fieldError = _fieldErrors[part.id];
    final roleLabel = part.ac != null
        ? 'دامنه پیک AC'
        : whatIfValueLabel(part.type);
    final unit = formatPartUnit(part.type);
    final sliderAvailable = canUseWhatIfSlider(baseVal);
    final sliderExp = whatIfSliderFromValue(baseVal, currentVal);
    final isPartChanged = (currentVal - baseVal).abs() >= kWhatIfZeroEpsilon;

    final modifiedParts = [
      for (final p in _editableParts)
        if ((_values[p.id]! - _baselineValues[p.id]!).abs() >=
            kWhatIfZeroEpsilon)
          p,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'انتخاب المان برای تغییر مقدار',
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final candidate in _editableParts)
              ChoiceChip(
                selected: candidate.id == _selectedPartId,
                onSelected: (_) =>
                    setState(() => _selectedPartId = candidate.id),
                visualDensity: VisualDensity.compact,
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        candidate.id,
                        style: engineeringTextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (_fieldErrors[candidate.id] != null) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Icons.error_rounded,
                        size: 13,
                        color: colorScheme.error,
                      ),
                    ] else if ((_values[candidate.id]! -
                                _baselineValues[candidate.id]!)
                            .abs() >=
                        kWhatIfZeroEpsilon) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.circle, size: 8, color: colorScheme.tertiary),
                    ],
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: fieldError != null
                  ? colorScheme.error.withValues(alpha: 0.6)
                  : isPartChanged
                  ? colorScheme.primary.withValues(alpha: 0.45)
                  : colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$roleLabel ${part.id} — ${partTypeShortLabel(part.type)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (isPartChanged || fieldError != null)
                    TextButton(
                      onPressed: () => _resetPart(part),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text(
                        'بازگردانی',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    'مقدار پایه:',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      formatPartValue(part.type, baseVal),
                      style: engineeringTextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Directionality(
                textDirection: TextDirection.ltr,
                child: TextField(
                  key: ValueKey('what_if_input_${part.id}'),
                  controller: _controllers[part.id],
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  style: engineeringTextStyle(fontSize: 13.5),
                  decoration: InputDecoration(
                    labelText: '$roleLabel ($unit)',
                    suffixText: unit,
                    border: const OutlineInputBorder(),
                    isDense: true,
                    errorText: fieldError,
                  ),
                  onChanged: (raw) => _onTextChanged(part, raw),
                ),
              ),
              if (sliderAvailable) ...[
                const SizedBox(height: 10),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Column(
                    children: [
                      Slider(
                        key: ValueKey('what_if_slider_${part.id}'),
                        min: kWhatIfMinLogScale,
                        max: kWhatIfMaxLogScale,
                        value: sliderExp,
                        onChanged: (val) => _onSliderChanged(part, val),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '0.1×',
                              style: engineeringTextStyle(
                                fontSize: 10.5,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              '1×',
                              style: engineeringTextStyle(
                                fontSize: 10.5,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              '10×',
                              style: engineeringTextStyle(
                                fontSize: 10.5,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                const SizedBox(height: 8),
                Text(
                  'مقدار پایه صفر است؛ مقدار جدید را فقط به‌صورت عددی وارد کنید.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (modifiedParts.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'پارامترهای تغییریافته',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final mp in modifiedParts)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colorScheme.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      '${mp.id}: ${formatPartValue(mp.type, _baselineValues[mp.id])} → ${formatPartValue(mp.type, _values[mp.id])}',
                      style: engineeringTextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildComparisonBody(BuildContext context) {
    final tokens = AppTokens.of(context);

    // If all inputs are valid but the modified circuit cannot be solved (e.g.,
    // singular matrix due to dependent source gain), show Persian ErrorBanner.
    if (!_hasValidationErrors && !_modifiedAnalysis.isValid) {
      return ErrorBanner(
        title: _modifiedAnalysis.errorTitle ?? 'خطا در حل مدار تغییریافته',
        message: _modifiedAnalysis.errorMessage ?? '',
        involvedIds: _modifiedAnalysis.involvedIds,
      );
    }

    if (_isAc) {
      final acCmp = _lastValidAcComparison;
      if (acCmp == null) {
        return ErrorBanner(
          title: widget.baselineAnalysis.errorTitle ?? 'مدار پایه قابل حل نیست',
          message: widget.baselineAnalysis.errorMessage ?? '',
          involvedIds: widget.baselineAnalysis.involvedIds,
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(title: 'ولتاژ فازوری گره‌ها (قبل و بعد)'),
          const SizedBox(height: 6),
          for (final row in acCmp.nodeVoltages)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: row.changed
                    ? tokens.primary.withValues(alpha: 0.08)
                    : tokens.surface,
                borderRadius: BorderRadius.circular(AppRadius.field),
                border: Border.all(
                  color: row.changed ? tokens.primary.withValues(alpha: 0.4) : tokens.outline,
                ),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      row.isGround ? 'GND (${row.node})' : 'N${row.node}',
                      style: engineeringTextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: tokens.primary,
                      ),
                    ),
                  ),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      '${formatAcPhasorPolar(row.before, 'V')} → ${formatAcPhasorPolar(row.after, 'V')}',
                      style: engineeringTextStyle(
                        fontSize: 12,
                        fontWeight: row.changed ? FontWeight.w700 : FontWeight.w500,
                        color: row.changed ? tokens.emphasis : tokens.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          _SectionTitle(title: 'جریان و توان مختلط شاخه‌ها (قبل و بعد)'),
          const SizedBox(height: 6),
          for (final br in acCmp.branches)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: br.changed
                    ? tokens.primary.withValues(alpha: 0.06)
                    : tokens.surface,
                borderRadius: BorderRadius.circular(AppRadius.field),
                border: Border.all(
                  color: br.changed ? tokens.primary.withValues(alpha: 0.35) : tokens.outline,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      '${br.elementId} (${br.type.jsonName})',
                      style: engineeringTextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      'I: ${formatAcPhasorPolar(br.currentBefore, 'A')} → ${formatAcPhasorPolar(br.currentAfter, 'A')}',
                      style: engineeringTextStyle(
                        fontSize: 11.5,
                        fontWeight: br.currentChanged ? FontWeight.w700 : FontWeight.w500,
                        color: br.currentChanged ? tokens.primary : tokens.ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      'P: ${formatEngineering(br.powerBefore.re, 'W', significantDigits: 3)} → ${formatEngineering(br.powerAfter.re, 'W', significantDigits: 3)}  •  Q: ${formatEngineering(br.powerBefore.im, 'var', significantDigits: 3)} → ${formatEngineering(br.powerAfter.im, 'var', significantDigits: 3)}',
                      style: engineeringTextStyle(
                        fontSize: 11,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    final comparison = _lastValidComparison;
    if (comparison == null) {
      return ErrorBanner(
        title: widget.baselineAnalysis.errorTitle ?? 'مدار پایه قابل حل نیست',
        message: widget.baselineAnalysis.errorMessage ?? '',
        involvedIds: widget.baselineAnalysis.involvedIds,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hasValidationErrors) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.warningContainer,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: tokens.warning.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: tokens.warning,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'یکی از ورودی‌ها نامعتبر است؛ آخرین نتیجه معتبر نمایش داده می‌شود.',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.warning,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (comparison.queries.isNotEmpty ||
            comparison.queryErrorTitle != null) ...[
          _SectionTitle(title: 'پاسخ پرسش‌ها (قبل و بعد)'),
          const SizedBox(height: 6),
          if (comparison.queryErrorTitle != null)
            ErrorBanner(
              title: comparison.queryErrorTitle!,
              message: comparison.queryErrorMessage ?? '',
              involvedIds: comparison.queryErrorIds,
            )
          else
            for (final qc in comparison.queries) ...[
              _QueryComparisonCard(comparison: qc),
              const SizedBox(height: 8),
            ],
          const SizedBox(height: 10),
        ],
        _SectionTitle(title: 'ولتاژ گره‌ها (V)'),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(AppRadius.field),
            border: Border.all(color: tokens.outline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Table(
            columnWidths: const {
              0: FlexColumnWidth(1.2),
              1: FlexColumnWidth(1.1),
              2: FlexColumnWidth(1.1),
              3: FlexColumnWidth(1.4),
            },
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            border: TableBorder(
              horizontalInside: BorderSide(color: tokens.outline, width: 1),
            ),
            children: [
              TableRow(
                decoration: BoxDecoration(color: tokens.surfaceAlt),
                children: [
                  for (final h in const ['گره', 'قبل', 'بعد', 'تغییر (Δ)'])
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      child: Text(
                        h,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                ],
              ),
              for (final row in comparison.nodeVoltages)
                TableRow(
                  decoration: BoxDecoration(
                    color: row.voltage.changed
                        ? tokens.primary.withValues(alpha: 0.08)
                        : Colors.transparent,
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          row.isGround ? 'GND (${row.node})' : 'N${row.node}',
                          style: engineeringTextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 8,
                      ),
                      child: _MetricText(
                        text: formatVoltage(row.voltage.before ?? 0.0),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 8,
                      ),
                      child: _MetricText(
                        text: formatVoltage(row.voltage.after ?? 0.0),
                        highlight: row.voltage.changed,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 8,
                      ),
                      child: _DeltaCell(
                        delta: row.voltage,
                        formatAbs: formatVoltage,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SectionTitle(title: 'جریان (I) و توان (P) شاخه‌ها'),
        const SizedBox(height: 6),
        for (final branch in comparison.branches) ...[
          _BranchComparisonCard(branch: branch),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _KeyChangesStrip extends StatelessWidget {
  const _KeyChangesStrip({required this.comparison});

  final WhatIfComparison comparison;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final items = <(String label, String valueText)>[];

    // Queries first.
    for (final q in comparison.queries) {
      if (!q.changed) continue;
      for (final (label, kind, delta) in q.metrics) {
        if (!delta.changed || delta.after == null) continue;
        final text = switch (kind) {
          'V' => formatVoltage(delta.after!),
          'I' => formatCurrent(delta.after!),
          'P' => formatPower(delta.after!),
          'R' => formatResistance(delta.after!),
          _ => delta.after!.toString(),
        };
        items.add((label, text));
        if (items.length >= 3) break;
      }
      if (items.length >= 3) break;
    }

    // Otherwise largest changed branches.
    if (items.length < 3) {
      final changedBranches =
          comparison.branches.where((b) => b.changed).toList()..sort((a, b) {
            final da = (a.power.delta ?? 0).abs();
            final db = (b.power.delta ?? 0).abs();
            return db.compareTo(da);
          });
      for (final b in changedBranches) {
        if (b.power.changed && b.power.after != null) {
          items.add(('P(${b.elementId})', formatPower(b.power.after!)));
        } else if (b.current.changed && b.current.after != null) {
          items.add(('I(${b.elementId})', formatCurrent(b.current.after!)));
        }
        if (items.length >= 3) break;
      }
    }

    if (items.isEmpty) return const SizedBox.shrink();

    return Container(
      key: const Key('what_if_key_changes_strip'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceAlt,
        border: Border(bottom: BorderSide(color: tokens.outline)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (label, val) in items)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surface,
                      borderRadius: BorderRadius.circular(AppRadius.capsule),
                      border: Border.all(color: tokens.outline),
                    ),
                    child: Text(
                      '$label: $val',
                      style: engineeringTextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.primary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(fontWeight: FontWeight.w700),
    );
  }
}

class _MetricText extends StatelessWidget {
  const _MetricText({required this.text, this.highlight = false});

  final String text;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        text,
        style: engineeringTextStyle(
          fontSize: 12,
          fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
          color: highlight ? colorScheme.primary : colorScheme.onSurface,
        ),
      ),
    );
  }
}

class _DeltaCell extends StatelessWidget {
  const _DeltaCell({required this.delta, required this.formatAbs});

  final ValueDelta delta;
  final String Function(double) formatAbs;

  String _formatSignedDelta() {
    final d = delta.delta;
    if (d == null) return '—';
    if (!delta.changed || d == 0.0) return '0';
    final sign = d > 0 ? '+' : '−';
    return '$sign${formatAbs(d.abs())}';
  }

  String? _formatPercent() {
    final pct = delta.percentChange;
    if (pct == null || !delta.changed) return null;
    final sign = pct > 0 ? '+' : '−';
    return '$sign${pct.abs().toStringAsFixed(1)}%';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    if (!delta.changed) {
      return Text(
        'بدون تغییر',
        style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
      );
    }
    final d = delta.delta;
    final color = d == null
        ? tokens.warning
        : d > 0
        ? tokens.success
        : tokens.warning;
    final pctText = _formatPercent();

    return Wrap(
      spacing: 5,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            _formatSignedDelta(),
            style: engineeringTextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
        if (pctText != null)
          Directionality(
            textDirection: TextDirection.ltr,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                pctText,
                style: engineeringTextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _BranchComparisonCard extends StatelessWidget {
  const _BranchComparisonCard({required this.branch});

  final BranchComparison branch;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final afterCurrent = branch.current.after ?? 0.0;
    final showNegNote = isNegativeCurrent(afterCurrent);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: branch.changed
            ? colorScheme.primaryContainer.withValues(alpha: 0.2)
            : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: branch.changed
              ? colorScheme.primary.withValues(alpha: 0.35)
              : colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  '${branch.elementId} (${branch.type.jsonName})',
                  style: engineeringTextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (branch.current.directionFlipped)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.warningContainer,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: tokens.warning.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    'تغییر جهت',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.warning,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          _MetricComparisonRow(
            label: 'جریان (I)',
            delta: branch.current,
            formatVal: formatCurrent,
          ),
          const SizedBox(height: 4),
          _MetricComparisonRow(
            label: 'توان (P)',
            delta: branch.power,
            formatVal: formatPower,
          ),
          if (showNegNote) ...[
            const SizedBox(height: 5),
            Row(
              children: [
                Icon(
                  Icons.swap_horiz_rounded,
                  size: 13.5,
                  color: tokens.warning,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    kNegativeCurrentNote,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.warning,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _QueryComparisonCard extends StatelessWidget {
  const _QueryComparisonCard({required this.comparison});

  final QueryComparison comparison;

  String _titleFor(core.QueryAnswer ans) => switch (ans) {
    core.VoltageAnswer(:final between) =>
      'ولتاژ V(${between[0]}, ${between[1]})',
    core.CurrentAnswer(:final element) => 'جریان I($element)',
    core.PowerAnswer(:final element) => 'توان P($element)',
    core.TheveninAnswer(:final port) => 'معادل تونن (${port[0]}, ${port[1]})',
    core.NortonAnswer(:final port) => 'معادل نورتون (${port[0]}, ${port[1]})',
  };

  String Function(double) _formatterFor(String kind) => switch (kind) {
    'V' => formatVoltage,
    'I' => formatCurrent,
    'P' => formatPower,
    'R' => formatResistance,
    _ => (v) => v.toString(),
  };

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: comparison.changed
            ? colorScheme.tertiaryContainer.withValues(alpha: 0.35)
            : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: comparison.changed
              ? colorScheme.tertiary.withValues(alpha: 0.4)
              : colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _titleFor(comparison.before),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          for (final (label, kind, delta) in comparison.metrics) ...[
            _MetricComparisonRow(
              label: label,
              delta: delta,
              formatVal: _formatterFor(kind),
            ),
            const SizedBox(height: 3),
          ],
        ],
      ),
    );
  }
}

class _MetricComparisonRow extends StatelessWidget {
  const _MetricComparisonRow({
    required this.label,
    required this.delta,
    required this.formatVal,
  });

  final String label;
  final ValueDelta delta;
  final String Function(double) formatVal;

  String _fmtNullable(double? v) => v == null ? 'تعریف‌نشده' : formatVal(v);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '$label:',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            '${_fmtNullable(delta.before)} → ${_fmtNullable(delta.after)}',
            style: engineeringTextStyle(
              fontSize: 11.5,
              fontWeight: delta.changed ? FontWeight.w700 : FontWeight.w500,
              color: delta.changed
                  ? colorScheme.primary
                  : colorScheme.onSurface,
            ),
          ),
        ),
        _DeltaCell(delta: delta, formatAbs: formatVal),
      ],
    );
  }
}
