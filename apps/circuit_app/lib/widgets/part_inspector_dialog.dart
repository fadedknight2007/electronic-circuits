import 'package:circuit_core/circuit_core.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/numeric_input.dart';
import '../utils/typography.dart';

sealed class PartInspectorAction {
  const PartInspectorAction();
}

final class UpdatePartAction extends PartInspectorAction {
  const UpdatePartAction(this.part);
  final SchematicPart part;
}

final class DeletePartAction extends PartInspectorAction {
  const DeletePartAction(this.partId);
  final String partId;
}

final class SwapPinsAction extends PartInspectorAction {
  const SwapPinsAction(this.partId);
  final String partId;
}

final class RotateOpampAction extends PartInspectorAction {
  const RotateOpampAction(this.partId);
  final String partId;
}

/// Returns the dependent source [PartType] preserving [current]'s output kind
/// (voltage vs. current) while matching the selected control [kind].
PartType partTypeForControlKind(PartType current, ControlKind kind) {
  final isVoltageOutput = current == PartType.vcvs || current == PartType.ccvs;
  return switch (kind) {
    ControlKind.voltage => isVoltageOutput ? PartType.vcvs : PartType.vccs,
    ControlKind.current => isVoltageOutput ? PartType.ccvs : PartType.cccs,
    ControlKind.none => current,
  };
}

/// Opens the Phase 2 Material You part inspector as a modal bottom sheet on
/// narrow viewports (< 900) and a compact dialog (max width 420) on wide.
Future<PartInspectorAction?> showPartInspectorDialog(
  BuildContext context, {
  required Schematic schematic,
  required SchematicPart part,
}) {
  final isWide = MediaQuery.sizeOf(context).width >= 900;
  final body = _PartInspectorBody(
    schematic: schematic,
    part: part,
    isSheet: !isWide,
  );

  if (isWide) {
    return showDialog<PartInspectorAction>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: AppTokens.of(dialogContext).surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 420,
              maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.88,
            ),
            child: body,
          ),
        ),
      ),
    );
  }

  return showModalBottomSheet<PartInspectorAction>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTokens.of(context).surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (sheetContext) => Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.9,
          ),
          child: body,
        ),
      ),
    ),
  );
}

class _PartInspectorBody extends StatefulWidget {
  const _PartInspectorBody({
    required this.schematic,
    required this.part,
    required this.isSheet,
  });

  final Schematic schematic;
  final SchematicPart part;
  final bool isSheet;

  @override
  State<_PartInspectorBody> createState() => _PartInspectorBodyState();
}

class _PartInspectorBodyState extends State<_PartInspectorBody> {
  late final TextEditingController _valueController;
  late final TextEditingController _acPhaseController;
  late final String _initialText;
  late final UnitOption _initialUnit;

  late bool _isAcMode;
  late ControlKind _selectedControlKind;
  late UnitOption _selectedUnit;
  PinRef? _selectedPlusRef;
  PinRef? _selectedMinusRef;
  String? _selectedCurrentRef;
  String? _errorText;

  bool get _isIndependentSource =>
      widget.part.type == PartType.v || widget.part.type == PartType.i;

  bool get _isDependentSource =>
      widget.part.type.controlKind != ControlKind.none;

  PartType get _effectiveType => _isDependentSource
      ? partTypeForControlKind(widget.part.type, _selectedControlKind)
      : widget.part.type;

  @override
  void initState() {
    super.initState();
    final part = widget.part;
    _isAcMode = part.ac != null;
    _selectedControlKind = part.type.controlKind;
    final seedValue = part.ac != null ? part.ac!.amplitude : part.value;
    _initialUnit = pickInitialUnit(part.type, seedValue);
    _selectedUnit = _initialUnit;

    if (seedValue != null && part.type != PartType.gnd) {
      final shown = seedValue / _initialUnit.factorToBase;
      _initialText = formatEditableNumber(shown);
    } else {
      _initialText = '';
    }
    _valueController = TextEditingController(text: _initialText);
    _acPhaseController = TextEditingController(
      text: part.ac != null ? formatEditableNumber(part.ac!.phaseDeg) : '0',
    );

    final vCtrl = part.control?.voltage;
    if (vCtrl != null && vCtrl.length == 2) {
      _selectedPlusRef = vCtrl[0];
      _selectedMinusRef = vCtrl[1];
    }
    _selectedCurrentRef = part.control?.current;
  }

  @override
  void dispose() {
    _valueController.dispose();
    _acPhaseController.dispose();
    super.dispose();
  }

  List<PinRef> _allPinOptions() {
    final options = <PinRef>[];
    for (final p in widget.schematic.parts) {
      for (final pinName in p.type.pinNames) {
        options.add(PinRef(part: p.id, pin: pinName));
      }
    }
    return options;
  }

  void _toggleSign() {
    final text = _valueController.text.trim();
    if (text.isEmpty) {
      setState(() {
        _valueController.value = const TextEditingValue(
          text: '-',
          selection: TextSelection.collapsed(offset: 1),
        );
        _errorText = null;
      });
      return;
    }
    final normalized = normalizeNumericInput(text);
    final next = normalized.startsWith('-')
        ? normalized.substring(1)
        : '-$normalized';
    setState(() {
      _valueController.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
      _errorText = null;
    });
  }

  void _selectPreset(double preset) {
    FocusScope.of(context).unfocus();
    final formatted = formatEditableNumber(preset);
    setState(() {
      _valueController.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
      _errorText = null;
    });
  }

  double? _currentShownValue() {
    final parsed = parseNumericInput(_valueController.text);
    if (parsed.isEmpty || parsed.error != null) return null;
    return parsed.value;
  }

  void _switchControlKind(ControlKind nextKind) {
    if (_selectedControlKind == nextKind) return;
    final currentParsed = parseNumericInput(_valueController.text);
    final baseValue = currentParsed.value != null
        ? roundToSignificantDigits(
            currentParsed.value! * _selectedUnit.factorToBase,
            15,
          )
        : widget.part.value;

    setState(() {
      _selectedControlKind = nextKind;
      _errorText = null;
      final newType = _effectiveType;
      final options = unitOptionsForPartType(newType);
      if (options.isNotEmpty) {
        _selectedUnit = pickInitialUnit(newType, baseValue);
        if (currentParsed.value != null) {
          final nextShown = baseValue! / _selectedUnit.factorToBase;
          final formatted = formatEditableNumber(nextShown);
          _valueController.value = TextEditingValue(
            text: formatted,
            selection: TextSelection.collapsed(offset: formatted.length),
          );
        }
      }
    });
  }

  void _apply() {
    final part = widget.part;
    if (part.type == PartType.gnd) {
      Navigator.of(context).pop();
      return;
    }

    final effectiveType = _effectiveType;
    final textUnchanged = _valueController.text == _initialText;
    final unitUnchanged =
        _selectedUnit.label == _initialUnit.label &&
        _selectedUnit.factorToBase == _initialUnit.factorToBase;
    final typeUnchanged = effectiveType == part.type;

    if (_isIndependentSource && _isAcMode) {
      final parsedAmp = parseNumericInput(
        _valueController.text,
        mustBePositive: false,
      );
      if (parsedAmp.error != null || parsedAmp.isEmpty || parsedAmp.value == null) {
        setState(
          () => _errorText = parsedAmp.error ?? 'دامنه پیک AC را وارد کنید.',
        );
        return;
      }
      final amp = roundToSignificantDigits(
        parsedAmp.value! * _selectedUnit.factorToBase,
        15,
      );
      if (amp < 0.0 || !amp.isFinite) {
        setState(() => _errorText = 'دامنه پیک AC باید نامنفی باشد.');
        return;
      }
      final parsedPhase = parseNumericInput(
        _acPhaseController.text,
        mustBePositive: false,
      );
      if (parsedPhase.error != null ||
          parsedPhase.isEmpty ||
          parsedPhase.value == null) {
        setState(
          () => _errorText = parsedPhase.error ?? 'فاز را بر حسب درجه وارد کنید.',
        );
        return;
      }
      try {
        final updated = SchematicPart(
          id: part.id,
          type: effectiveType,
          pins: part.pins,
          value: null,
          ac: AcSource(amplitude: amp, phaseDeg: parsedPhase.value!),
          confidence: part.confidence,
        );
        Navigator.of(context).pop(UpdatePartAction(updated));
      } on FormatException catch (e) {
        setState(() => _errorText = e.message);
      }
      return;
    }

    double? resolvedValue;
    if (!_isAcMode && part.ac == null && textUnchanged && unitUnchanged && typeUnchanged) {
      // Preserve the exact original double bit-for-bit when neither text nor
      // unit (nor type) was changed.
      resolvedValue = part.value;
    } else {
      final parsed = parseNumericInput(
        _valueController.text,
        mustBePositive:
            effectiveType == PartType.r ||
            effectiveType == PartType.c ||
            effectiveType == PartType.l,
      );
      if (parsed.error != null) {
        setState(() => _errorText = parsed.error);
        return;
      }
      if (!parsed.isEmpty && parsed.value != null) {
        resolvedValue = roundToSignificantDigits(
          parsed.value! * _selectedUnit.factorToBase,
          15,
        );
      } else {
        resolvedValue = null;
      }
    }

    SchematicControl? control;
    if (_isDependentSource) {
      if (_selectedControlKind == ControlKind.voltage) {
        if (_selectedPlusRef != null && _selectedMinusRef != null) {
          control = SchematicControl.voltage([
            _selectedPlusRef!,
            _selectedMinusRef!,
          ]);
        } else if (_selectedPlusRef != null ||
            _selectedMinusRef != null ||
            part.control != null) {
          setState(
            () => _errorText = 'دو پین کنترل ولتاژ (V+ و V−) را انتخاب کنید.',
          );
          return;
        }
      } else if (_selectedControlKind == ControlKind.current) {
        if (_selectedCurrentRef != null && _selectedCurrentRef!.isNotEmpty) {
          control = SchematicControl.current(_selectedCurrentRef!);
        } else if (part.control != null) {
          setState(() => _errorText = 'یک المان مرجع جریان انتخاب کنید.');
          return;
        }
      }
    }

    try {
      final updated = SchematicPart(
        id: part.id,
        type: effectiveType,
        pins: part.pins,
        value: resolvedValue,
        control: control,
        ac: null,
        confidence: part.confidence,
      );
      Navigator.of(context).pop(UpdatePartAction(updated));
    } on FormatException catch (e) {
      setState(() => _errorText = e.message);
    }
  }

  IconData _glyphFor(PartType type) {
    return switch (type) {
      PartType.r => Icons.waves_rounded,
      PartType.c => Icons.electrical_services_rounded,
      PartType.l => Icons.waves_rounded,
      PartType.v => Icons.battery_charging_full_rounded,
      PartType.i => Icons.arrow_forward_rounded,
      PartType.vcvs ||
      PartType.vccs ||
      PartType.ccvs ||
      PartType.cccs => Icons.change_history_rounded,
      PartType.opamp => Icons.change_history_rounded,
      PartType.gnd => Icons.power_input_rounded,
    };
  }

  Widget _buildHeader(BuildContext context, PartType effectiveType) {
    final tokens = AppTokens.of(context);
    final (boxBg, boxFg) = tokens.partIconBoxColors(effectiveType);
    final iconStyle = IconButton.styleFrom(
      minimumSize: const Size(48, 48),
      fixedSize: const Size(48, 48),
      padding: EdgeInsets.zero,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        widget.isSheet ? AppSpacing.sm : AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.md,
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: boxBg,
              borderRadius: BorderRadius.circular(AppRadius.iconBox),
            ),
            child: Icon(_glyphFor(effectiveType), color: boxFg, size: 22),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    widget.part.id,
                    style: engineeringTextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: tokens.emphasis,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  partTypeLabel(effectiveType),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                ),
              ],
            ),
          ),
          if (widget.part.type.pinCount == 2 ||
              widget.part.type == PartType.opamp)
            IconButton(
              tooltip: 'جابه‌جایی + و −',
              icon: const Icon(Icons.swap_horiz_rounded, size: 22),
              color: tokens.ink,
              style: iconStyle,
              onPressed: () =>
                  Navigator.of(context).pop(SwapPinsAction(widget.part.id)),
            ),
          if (widget.part.type == PartType.opamp)
            IconButton(
              tooltip: 'چرخش',
              icon: const Icon(Icons.rotate_right_rounded, size: 22),
              color: tokens.ink,
              style: iconStyle,
              onPressed: () =>
                  Navigator.of(context).pop(RotateOpampAction(widget.part.id)),
            ),
          IconButton(
            tooltip: 'حذف المان',
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 22,
              color: tokens.error,
            ),
            style: iconStyle,
            onPressed: () =>
                Navigator.of(context).pop(DeletePartAction(widget.part.id)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final part = widget.part;
    final effectiveType = _effectiveType;

    // GND shows header only plus close button.
    if (part.type == PartType.gnd) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.isSheet) _SheetHandle(),
          _buildHeader(context, effectiveType),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('بستن'),
            ),
          ),
        ],
      );
    }

    // OPAMP shows no value field, unit, or presets; only swap, rotate, delete,
    // and a short explanatory note.
    if (part.type == PartType.opamp) {
      final neutralTonalStyle = FilledButton.styleFrom(
        backgroundColor: tokens.surfaceAlt,
        foregroundColor: tokens.ink,
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontFamily: kPersianFontFamily,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.isSheet) _SheetHandle(),
          _buildHeader(context, effectiveType),
          Divider(color: tokens.outline, height: 1),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '+ و − ورودی‌ها هستند و out خروجی؛ خروجی نسبت به زمین سنجیده می‌شود.',
                  style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    FilledButton.tonalIcon(
                      key: const Key('inspector_opamp_swap'),
                      onPressed: () =>
                          Navigator.of(context).pop(SwapPinsAction(part.id)),
                      icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                      label: const Text('جابه‌جایی + و −'),
                      style: neutralTonalStyle,
                    ),
                    FilledButton.tonalIcon(
                      key: const Key('inspector_opamp_rotate'),
                      onPressed: () =>
                          Navigator.of(context).pop(RotateOpampAction(part.id)),
                      icon: const Icon(Icons.rotate_right_rounded, size: 18),
                      label: const Text('چرخش'),
                      style: neutralTonalStyle,
                    ),
                    OutlinedButton.icon(
                      key: const Key('inspector_opamp_delete'),
                      onPressed: () =>
                          Navigator.of(context).pop(DeletePartAction(part.id)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: tokens.error,
                        side: BorderSide(color: tokens.error),
                        minimumSize: const Size(48, 48),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('حذف'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    foregroundColor: tokens.inkMuted,
                  ),
                  child: const Text('بستن'),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final unitOptions = unitOptionsForPartType(effectiveType);
    final presets = quickPresetsForPartType(effectiveType);
    final siPresets = siPresetsForPartType(effectiveType);
    final currentShown = _currentShownValue();
    final pinOptions = _allPinOptions();
    final existingRefIsOpamp = widget.schematic.parts.any(
      (p) => p.id == _selectedCurrentRef && p.type == PartType.opamp,
    );
    final currentRefOptions = [
      for (final p in widget.schematic.parts)
        if (p.type != PartType.gnd &&
            (p.type != PartType.opamp || p.id == _selectedCurrentRef))
          p.id,
    ];
    final twoPinParts = widget.schematic.parts
        .where(
          (p) =>
              p.type != PartType.gnd &&
              p.type != PartType.opamp &&
              p.id != part.id,
        )
        .toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.isSheet) _SheetHandle(),
        _buildHeader(context, effectiveType),
        Divider(color: tokens.outline, height: 1),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isIndependentSource) ...[
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment<bool>(
                        value: false,
                        label: Text('DC (مستقیم)'),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        label: Text('AC (سینوسی)'),
                      ),
                    ],
                    selected: {_isAcMode},
                    onSelectionChanged: (sel) {
                      final nextAc = sel.first;
                      if (nextAc == _isAcMode) return;
                      setState(() {
                        _isAcMode = nextAc;
                        _errorText = null;
                        if (nextAc) {
                          final parsed = parseNumericInput(
                            _valueController.text,
                            mustBePositive: false,
                          );
                          final seedAbs =
                              (parsed.value != null && parsed.error == null)
                                  ? (parsed.value! * _selectedUnit.factorToBase)
                                      .abs()
                                  : (effectiveType == PartType.v ? 10.0 : 1.0);
                          final unit = pickInitialUnit(effectiveType, seedAbs);
                          _selectedUnit = unit;
                          _valueController.text = formatEditableNumber(
                            seedAbs / unit.factorToBase,
                          );
                          if (_acPhaseController.text.trim().isEmpty) {
                            _acPhaseController.text = '0';
                          }
                        } else {
                          final parsed = parseNumericInput(
                            _valueController.text,
                            mustBePositive: false,
                          );
                          if (parsed.value == null || parsed.error != null) {
                            final fallback =
                                effectiveType == PartType.v ? 5.0 : 0.005;
                            final unit = pickInitialUnit(
                              effectiveType,
                              fallback,
                            );
                            _selectedUnit = unit;
                            _valueController.text = formatEditableNumber(
                              fallback / unit.factorToBase,
                            );
                          }
                        }
                      });
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                Text(
                  _isIndependentSource && _isAcMode
                      ? 'دامنه پیک (Amplitude)'
                      : 'مقدار',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkMuted,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(
                          key: _isIndependentSource && _isAcMode
                              ? const Key('inspector_ac_amplitude_field')
                              : const Key('inspector_value_field'),
                          controller: _valueController,
                          textAlign: TextAlign.center,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              kAllowedNumericInputPattern,
                            ),
                          ],
                          style: engineeringTextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: tokens.emphasis,
                          ),
                          decoration: InputDecoration(
                            hintText: '—',
                            hintStyle: engineeringTextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              color: tokens.inkMuted.withValues(alpha: 0.45),
                            ),
                            suffixText: _selectedUnit.label,
                            suffixStyle: engineeringTextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkMuted,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.lg,
                              vertical: AppSpacing.md,
                            ),
                          ),
                          onChanged: (_) => setState(() => _errorText = null),
                          onSubmitted: (_) => _apply(),
                        ),
                      ),
                    ),
                    if (effectiveType != PartType.r &&
                        effectiveType != PartType.c &&
                        effectiveType != PartType.l &&
                        !(_isIndependentSource && _isAcMode)) ...[
                      const SizedBox(width: AppSpacing.sm),
                      Material(
                        color: tokens.surfaceAlt,
                        borderRadius: BorderRadius.circular(AppRadius.field),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(AppRadius.field),
                          onTap: _toggleSign,
                          child: Tooltip(
                            message: 'تغییر علامت',
                            child: SizedBox(
                              width: 48,
                              height: 56,
                              child: Center(
                                child: Text(
                                  '±',
                                  style: engineeringTextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.emphasis,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (unitOptions.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final unit in unitOptions)
                          _UnitPillChip(
                            label: unit.label,
                            selected: unit.label == _selectedUnit.label,
                            onTap: () => setState(() {
                              _selectedUnit = unit;
                              _errorText = null;
                            }),
                          ),
                      ],
                    ),
                  ),
                ],
                if (siPresets.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'مقادیر سریع',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final preset in siPresets)
                          _PresetPillChip(
                            label: preset.label,
                            selected:
                                currentShown != null &&
                                _selectedUnit.label == preset.unitLabel &&
                                (currentShown -
                                            (preset.siValue /
                                                _selectedUnit.factorToBase))
                                        .abs() <
                                    1e-9,
                            onTap: () => setState(() {
                              final matchingUnit = unitOptions.firstWhere(
                                (u) => u.label == preset.unitLabel,
                                orElse: () => _selectedUnit,
                              );
                              _selectedUnit = matchingUnit;
                              _valueController.text = preset.displayNumber;
                              _errorText = null;
                            }),
                          ),
                      ],
                    ),
                  ),
                ] else if (presets.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'مقادیر سریع',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final preset in presets)
                          _PresetPillChip(
                            label: formatEditableNumber(preset),
                            selected:
                                currentShown != null &&
                                (currentShown - preset).abs() < 1e-12,
                            onTap: () => _selectPreset(preset),
                          ),
                      ],
                    ),
                  ),
                ],
                if (_isIndependentSource && _isAcMode) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'فاز (درجه)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(
                      key: const Key('inspector_ac_phase_field'),
                      controller: _acPhaseController,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          kAllowedNumericInputPattern,
                        ),
                      ],
                      style: engineeringTextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: tokens.emphasis,
                      ),
                      decoration: InputDecoration(
                        suffixText: '°',
                        suffixStyle: engineeringTextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkMuted,
                        ),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() => _errorText = null),
                      onSubmitted: (_) => _apply(),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final deg in const [-90.0, 0.0, 45.0, 90.0])
                          _PresetPillChip(
                            label: deg < 0
                                ? '−${deg.abs().round()}°'
                                : '${deg.round()}°',
                            selected:
                                parseNumericInput(
                                  _acPhaseController.text,
                                  mustBePositive: false,
                                ).value ==
                                deg,
                            onTap: () => setState(() {
                              _acPhaseController.text = deg.round().toString();
                              _errorText = null;
                            }),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'مرجع کسینوسی (پیک): A·cos(ωt + φ)',
                    style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                  ),
                ],
                if (_isDependentSource) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Divider(color: tokens.outline, height: 1),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'نوع کنترل منبع وابسته',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  SegmentedButton<ControlKind>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment<ControlKind>(
                        value: ControlKind.voltage,
                        label: Text('کنترل ولتاژ (V)'),
                      ),
                      ButtonSegment<ControlKind>(
                        value: ControlKind.current,
                        label: Text('کنترل جریان (I)'),
                      ),
                    ],
                    selected: {_selectedControlKind},
                    onSelectionChanged: (selection) =>
                        _switchControlKind(selection.first),
                  ),
                  if (effectiveType != part.type) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'نوع المان به ${effectiveType.jsonName} تغییر می‌کند.',
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
                if (_isDependentSource &&
                    _selectedControlKind == ControlKind.voltage) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'پین‌های کنترل ولتاژ (V+ و V−)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                  if (twoPinParts.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final candidate in twoPinParts)
                          if (candidate.type.pinNames.length >= 2)
                            ActionChip(
                              label: Text(
                                'دو سر ${candidate.id}',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              onPressed: () {
                                setState(() {
                                  _selectedPlusRef = PinRef(
                                    part: candidate.id,
                                    pin: candidate.type.pinNames[0],
                                  );
                                  _selectedMinusRef = PinRef(
                                    part: candidate.id,
                                    pin: candidate.type.pinNames[1],
                                  );
                                  _errorText = null;
                                });
                              },
                            ),
                      ],
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Column(
                      children: [
                        DropdownButtonFormField<PinRef>(
                          key: ValueKey('plus_$_selectedPlusRef'),
                          initialValue: pinOptions.contains(_selectedPlusRef)
                              ? _selectedPlusRef
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'پین مثبت (V+)',
                            isDense: true,
                          ),
                          items: [
                            for (final ref in pinOptions)
                              DropdownMenuItem(
                                value: ref,
                                child: Text(
                                  formatPinPickerLabel(widget.schematic, ref),
                                  style: engineeringTextStyle(fontSize: 12.5),
                                ),
                              ),
                          ],
                          onChanged: (val) =>
                              setState(() => _selectedPlusRef = val),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        DropdownButtonFormField<PinRef>(
                          key: ValueKey('minus_$_selectedMinusRef'),
                          initialValue: pinOptions.contains(_selectedMinusRef)
                              ? _selectedMinusRef
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'پین منفی (V−)',
                            isDense: true,
                          ),
                          items: [
                            for (final ref in pinOptions)
                              DropdownMenuItem(
                                value: ref,
                                child: Text(
                                  formatPinPickerLabel(widget.schematic, ref),
                                  style: engineeringTextStyle(fontSize: 12.5),
                                ),
                              ),
                          ],
                          onChanged: (val) =>
                              setState(() => _selectedMinusRef = val),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_isDependentSource &&
                    _selectedControlKind == ControlKind.current) ...[
                  const SizedBox(height: AppSpacing.md),
                  DropdownButtonFormField<String>(
                    key: ValueKey('curr_$_selectedCurrentRef'),
                    initialValue:
                        currentRefOptions.contains(_selectedCurrentRef)
                        ? _selectedCurrentRef
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'المان مرجع جریان',
                    ),
                    items: [
                      for (final id in currentRefOptions)
                        DropdownMenuItem(
                          value: id,
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              id,
                              style: engineeringTextStyle(fontSize: 12.5),
                            ),
                          ),
                        ),
                    ],
                    onChanged: (val) =>
                        setState(() => _selectedCurrentRef = val),
                  ),
                  if (existingRefIsOpamp) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'توضیح گام‌به‌گام برای کنترل با جریان خروجی آپ‌امپ پشتیبانی نمی‌شود.',
                      style: TextStyle(
                        color: tokens.warning,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
                if (_errorText != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    _errorText!,
                    style: TextStyle(
                      color: tokens.error,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Divider(color: tokens.outline, height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                onPressed: _apply,
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.accent,
                  foregroundColor: tokens.onAccent,
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                    fontFamily: kPersianFontFamily,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                icon: const Icon(Icons.check_rounded, size: 22),
                label: const Text('اعمال تغییرات'),
              ),
              const SizedBox(height: AppSpacing.xs),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: tokens.inkMuted,
                ),
                child: const Text('انصراف'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SheetHandle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Center(
        child: Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: tokens.outlineStrong.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(AppRadius.capsule),
          ),
        ),
      ),
    );
  }
}

class _UnitPillChip extends StatelessWidget {
  const _UnitPillChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Material(
      color: selected ? tokens.emphasis : tokens.surfaceAlt,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 56, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          alignment: Alignment.center,
          child: Text(
            label,
            style: engineeringTextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: selected ? tokens.onEmphasis : tokens.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _PresetPillChip extends StatelessWidget {
  const _PresetPillChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Material(
      color: selected ? tokens.accent : tokens.surfaceAlt,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 54, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          alignment: Alignment.center,
          child: Text(
            label,
            style: engineeringTextStyle(
              fontSize: selected ? 19 : 14,
              fontWeight: FontWeight.w700,
              color: selected ? tokens.onAccent : tokens.ink,
            ),
          ),
        ),
      ),
    );
  }
}
