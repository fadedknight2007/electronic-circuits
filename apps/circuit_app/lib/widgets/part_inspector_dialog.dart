import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/equation_formatter.dart';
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

Future<PartInspectorAction?> showPartInspectorDialog(
  BuildContext context, {
  required Schematic schematic,
  required SchematicPart part,
}) {
  return showDialog<PartInspectorAction>(
    context: context,
    builder: (context) => _PartInspectorDialog(
      schematic: schematic,
      part: part,
    ),
  );
}

class _PartInspectorDialog extends StatefulWidget {
  const _PartInspectorDialog({
    required this.schematic,
    required this.part,
  });

  final Schematic schematic;
  final SchematicPart part;

  @override
  State<_PartInspectorDialog> createState() => _PartInspectorDialogState();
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

class _PartInspectorDialogState extends State<_PartInspectorDialog> {
  late final TextEditingController _valueController;
  late ControlKind _selectedControlKind;
  PinRef? _selectedPlusRef;
  PinRef? _selectedMinusRef;
  String? _selectedCurrentRef;
  String? _errorText;

  bool get _isDependentSource =>
      widget.part.type.controlKind != ControlKind.none;

  PartType get _effectiveType => _isDependentSource
      ? partTypeForControlKind(widget.part.type, _selectedControlKind)
      : widget.part.type;

  @override
  void initState() {
    super.initState();
    final part = widget.part;
    _selectedControlKind = part.type.controlKind;
    _valueController = TextEditingController(
      text: part.value != null ? _cleanNumString(part.value!) : '',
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
    super.dispose();
  }

  String _cleanNumString(double v) {
    if (v == v.roundToDouble() && v.abs() < 1e9) {
      return v.round().toString();
    }
    return v.toString();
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

  void _apply() {
    final part = widget.part;
    if (part.type == PartType.gnd) {
      Navigator.of(context).pop();
      return;
    }

    final rawText = _valueController.text.trim();
    double? parsedVal;
    if (rawText.isNotEmpty) {
      parsedVal = double.tryParse(rawText);
      if (parsedVal == null || !parsedVal.isFinite) {
        setState(() => _errorText = 'مقدار عددی نامعتبر است.');
        return;
      }
      if (part.type == PartType.r && parsedVal <= 0) {
        setState(() => _errorText = 'مقدار مقاومت باید بزرگ‌تر از صفر باشد.');
        return;
      }
    }

    final effectiveType = _effectiveType;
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
        value: parsedVal,
        control: control,
        confidence: part.confidence,
      );
      Navigator.of(context).pop(UpdatePartAction(updated));
    } on FormatException catch (e) {
      setState(() => _errorText = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final part = widget.part;
    final effectiveType = _effectiveType;
    final unit = formatPartUnit(effectiveType);
    final pinNames = effectiveType.pinNames;
    final pinOptions = _allPinOptions();
    final currentRefOptions = widget.schematic.parts
        .where((p) => p.type != PartType.gnd)
        .map((p) => p.id)
        .toList();
    final twoPinParts = widget.schematic.parts
        .where((p) => p.type != PartType.gnd && p.id != part.id)
        .toList();

    final pinsSummary = [
      for (var i = 0; i < part.pins.length; i++)
        '${pinNames[i]}: (${part.pins[i].x}, ${part.pins[i].y})',
    ].join('  •  ');

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.tune_rounded, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'ویرایش ${part.id} — ${partTypeShortLabel(effectiveType)}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 390,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  partTypeLabel(effectiveType),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    pinsSummary,
                    style: engineeringTextStyle(fontSize: 12),
                  ),
                ),
                if (part.type != PartType.gnd) ...[
                  const SizedBox(height: 14),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(
                      controller: _valueController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Value ($unit)',
                        border: const OutlineInputBorder(),
                        suffixText: unit,
                        hintText: 'null',
                        helperText: effectiveType == PartType.r
                            ? 'مقدار به اهم (یا خالی برای مقدار نامشخص)'
                            : effectiveType == PartType.i
                                ? 'مقدار به آمپر (یا خالی برای مقدار نامشخص)'
                                : 'خالی = مقدار نامشخص (null)',
                      ),
                    ),
                  ),
                ],
                if (_isDependentSource) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'نوع کنترل منبع وابسته',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<ControlKind>(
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
                    onSelectionChanged: (selection) {
                      setState(() {
                        _selectedControlKind = selection.first;
                        _errorText = null;
                      });
                    },
                  ),
                  if (effectiveType != part.type) ...[
                    const SizedBox(height: 6),
                    Text(
                      'نوع المان به ${effectiveType.jsonName} تغییر می‌کند.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
                if (_isDependentSource &&
                    _selectedControlKind == ControlKind.voltage) ...[
                  const SizedBox(height: 14),
                  const Text(
                    'پین‌های کنترل ولتاژ (V+ و V−)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  if (twoPinParts.isNotEmpty) ...[
                    const SizedBox(height: 6),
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
                                });
                              },
                            ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<PinRef>(
                            key: ValueKey('plus_$_selectedPlusRef'),
                            initialValue: pinOptions.contains(_selectedPlusRef)
                                ? _selectedPlusRef
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'V+ pin',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: [
                              for (final ref in pinOptions)
                                DropdownMenuItem(
                                  value: ref,
                                  child: Text(
                                    formatPinRef(ref),
                                    style: engineeringTextStyle(fontSize: 12.5),
                                  ),
                                ),
                            ],
                            onChanged: (val) =>
                                setState(() => _selectedPlusRef = val),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<PinRef>(
                            key: ValueKey('minus_$_selectedMinusRef'),
                            initialValue: pinOptions.contains(_selectedMinusRef)
                                ? _selectedMinusRef
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'V− pin',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: [
                              for (final ref in pinOptions)
                                DropdownMenuItem(
                                  value: ref,
                                  child: Text(
                                    formatPinRef(ref),
                                    style: engineeringTextStyle(fontSize: 12.5),
                                  ),
                                ),
                            ],
                            onChanged: (val) =>
                                setState(() => _selectedMinusRef = val),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_isDependentSource &&
                    _selectedControlKind == ControlKind.current) ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    key: ValueKey('curr_$_selectedCurrentRef'),
                    initialValue: currentRefOptions.contains(_selectedCurrentRef)
                        ? _selectedCurrentRef
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'المان مرجع جریان',
                      border: OutlineInputBorder(),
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
                ],
                if (_errorText != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _errorText!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                if (part.type.pinCount == 2) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () =>
                        Navigator.of(context).pop(SwapPinsAction(part.id)),
                    icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                    label: const Text('جابه‌جایی پین‌ها (a / b)'),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () =>
                Navigator.of(context).pop(DeletePartAction(part.id)),
            icon: Icon(
              Icons.delete_outline,
              color: Theme.of(context).colorScheme.error,
              size: 18,
            ),
            label: Text(
              'حذف',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('انصراف'),
          ),
          if (part.type != PartType.gnd)
            FilledButton(
              onPressed: _apply,
              child: const Text('اعمال تغییرات'),
            ),
        ],
      ),
    );
  }
}
