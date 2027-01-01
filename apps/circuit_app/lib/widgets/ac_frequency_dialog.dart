import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/numeric_input.dart';
import '../utils/typography.dart';

/// Display unit choices in the AC frequency dialog, mapped down to
/// [AcFrequencyUnit.hz] or [AcFrequencyUnit.radPerSec] on save.
enum _DisplayFreqUnit {
  hz('Hz', AcFrequencyUnit.hz, 1.0),
  khz('kHz', AcFrequencyUnit.hz, 1e3),
  mhz('MHz', AcFrequencyUnit.hz, 1e6),
  rad('rad/s', AcFrequencyUnit.radPerSec, 1.0),
  krad('krad/s', AcFrequencyUnit.radPerSec, 1e3);

  const _DisplayFreqUnit(this.label, this.baseUnit, this.scale);

  final String label;
  final AcFrequencyUnit baseUnit;
  final double scale;
}

/// Sentinel returned by [showAcFrequencyDialog] when the user chooses to clear
/// the circuit frequency.
const Object _kClearFrequency = Object();

/// Opens a Material You dialog for editing the circuit-level [AcFrequency].
///
/// Returns:
/// - `AcFrequency` when saved,
/// - `null` when dismissed/cancelled (no change),
/// - `({bool cleared})` record when cleared (`canClear == true`).
Future<({bool cancelled, AcFrequency? frequency})> showAcFrequencyDialog(
  BuildContext context, {
  required AcFrequency? current,
  required bool hasAcSources,
}) async {
  final result = await showDialog<Object?>(
    context: context,
    builder: (dialogContext) => Directionality(
      textDirection: TextDirection.rtl,
      child: _AcFrequencyDialog(
        current: current,
        hasAcSources: hasAcSources,
      ),
    ),
  );
  if (result == null) {
    return (cancelled: true, frequency: null);
  }
  if (identical(result, _kClearFrequency)) {
    return (cancelled: false, frequency: null);
  }
  return (cancelled: false, frequency: result as AcFrequency);
}

class _AcFrequencyDialog extends StatefulWidget {
  const _AcFrequencyDialog({
    required this.current,
    required this.hasAcSources,
  });

  final AcFrequency? current;
  final bool hasAcSources;

  @override
  State<_AcFrequencyDialog> createState() => _AcFrequencyDialogState();
}

class _AcFrequencyDialogState extends State<_AcFrequencyDialog> {
  late final TextEditingController _controller;
  late _DisplayFreqUnit _unit;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final cur = widget.current;
    if (cur == null) {
      _unit = _DisplayFreqUnit.hz;
      _controller = TextEditingController(text: '50');
    } else if (cur.unit == AcFrequencyUnit.hz) {
      if (cur.value >= 1e6) {
        _unit = _DisplayFreqUnit.mhz;
      } else if (cur.value >= 1e3) {
        _unit = _DisplayFreqUnit.khz;
      } else {
        _unit = _DisplayFreqUnit.hz;
      }
      _controller = TextEditingController(
        text: formatEditableNumber(cur.value / _unit.scale),
      );
    } else {
      if (cur.value >= 1e3 && cur.value % 1000 != 0) {
        _unit = _DisplayFreqUnit.krad;
      } else {
        _unit = _DisplayFreqUnit.rad;
      }
      _controller = TextEditingController(
        text: formatEditableNumber(cur.value / _unit.scale),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  AcFrequency? _parseCurrent() {
    final parsed = parseNumericInput(_controller.text, mustBePositive: true);
    if (parsed.error != null || parsed.isEmpty || parsed.value == null) {
      return null;
    }
    return AcFrequency(
      value: roundToSignificantDigits(parsed.value! * _unit.scale, 15),
      unit: _unit.baseUnit,
    );
  }

  void _applyPreset(double value, _DisplayFreqUnit unit) {
    setState(() {
      _unit = unit;
      _controller.text = formatEditableNumber(value);
      _errorText = null;
    });
  }

  void _save() {
    final parsed = parseNumericInput(_controller.text, mustBePositive: true);
    if (parsed.error != null) {
      setState(() => _errorText = parsed.error);
      return;
    }
    if (parsed.isEmpty || parsed.value == null || parsed.value! <= 0) {
      setState(() => _errorText = 'فرکانس باید عددی مثبت و بزرگ‌تر از صفر باشد.');
      return;
    }
    final freq = AcFrequency(
      value: roundToSignificantDigits(parsed.value! * _unit.scale, 15),
      unit: _unit.baseUnit,
    );
    Navigator.of(context).pop(freq);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final preview = _parseCurrent();
    final secondaryText = preview == null
        ? null
        : (preview.unit == AcFrequencyUnit.hz
              ? 'ω = ${formatEngineering(preview.omega, 'rad/s')}'
              : 'f = ${formatEngineering(preview.omega / (2.0 * math.pi), 'Hz')}');

    final neutralTonal = FilledButton.styleFrom(
      backgroundColor: tokens.surfaceAlt,
      foregroundColor: tokens.ink,
      minimumSize: const Size(48, 48),
      shape: const StadiumBorder(),
      textStyle: const TextStyle(
        fontFamily: kPersianFontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
    );

    return AlertDialog(
      backgroundColor: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sheet),
      ),
      title: Text(
        'تنظیم فرکانس AC',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: tokens.ink,
        ),
      ),
      content: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, fieldConstraints) {
                  final textField = Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(
                      key: const Key('ac_frequency_field'),
                      controller: _controller,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          kAllowedNumericInputPattern,
                        ),
                      ],
                      style: engineeringTextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: tokens.emphasis,
                      ),
                      decoration: InputDecoration(
                        labelText: 'فرکانس',
                        errorText: _errorText,
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() => _errorText = null),
                      onSubmitted: (_) => _save(),
                    ),
                  );
                  final unitField = Directionality(
                    textDirection: TextDirection.ltr,
                    child: DropdownButtonFormField<_DisplayFreqUnit>(
                      key: ValueKey('freq_unit_${_unit.name}'),
                      initialValue: _unit,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'واحد',
                        isDense: true,
                      ),
                      items: [
                        for (final u in _DisplayFreqUnit.values)
                          DropdownMenuItem(
                            value: u,
                            child: Text(
                              u.label,
                              overflow: TextOverflow.ellipsis,
                              style: engineeringTextStyle(fontSize: 13),
                            ),
                          ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _unit = val;
                            _errorText = null;
                          });
                        }
                      },
                    ),
                  );
                  if (fieldConstraints.maxWidth < 260) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        textField,
                        const SizedBox(height: AppSpacing.sm),
                        unitField,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: textField),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(flex: 2, child: unitField),
                    ],
                  );
                },
              ),
              if (secondaryText != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    secondaryText,
                    style: engineeringTextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.xs + 2,
                runSpacing: AppSpacing.xs + 2,
                children: [
                  FilledButton.tonal(
                    onPressed: () => _applyPreset(50, _DisplayFreqUnit.hz),
                    style: neutralTonal,
                    child: const Text('50 Hz', textDirection: TextDirection.ltr),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _applyPreset(60, _DisplayFreqUnit.hz),
                    style: neutralTonal,
                    child: const Text('60 Hz', textDirection: TextDirection.ltr),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _applyPreset(1, _DisplayFreqUnit.khz),
                    style: neutralTonal,
                    child: const Text('1 kHz', textDirection: TextDirection.ltr),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _applyPreset(1000, _DisplayFreqUnit.rad),
                    style: neutralTonal,
                    child: const Text(
                      '1000 rad/s',
                      textDirection: TextDirection.ltr,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (!widget.hasAcSources && widget.current != null)
          TextButton(
            key: const Key('ac_frequency_clear'),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: tokens.error,
            ),
            onPressed: () => Navigator.of(context).pop(_kClearFrequency),
            child: const Text('حذف فرکانس'),
          ),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: tokens.inkMuted,
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('انصراف'),
        ),
        FilledButton(
          key: const Key('ac_frequency_save'),
          style: FilledButton.styleFrom(
            backgroundColor: tokens.accent,
            foregroundColor: tokens.onAccent,
            minimumSize: const Size(48, 48),
          ),
          onPressed: _save,
          child: const Text('ذخیره'),
        ),
      ],
    );
  }
}
