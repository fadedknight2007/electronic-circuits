import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/equation_formatter.dart';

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

class _PartInspectorDialogState extends State<_PartInspectorDialog> {
  late final TextEditingController _valueController;
  late final TextEditingController _px1Controller;
  late final TextEditingController _py1Controller;
  late final TextEditingController _px2Controller;
  late final TextEditingController _py2Controller;
  String? _selectedCurrentRef;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final part = widget.part;
    _valueController = TextEditingController(
      text: part.value != null ? _cleanNumString(part.value!) : '',
    );
    final vCtrl = part.control?.voltage;
    _px1Controller = TextEditingController(text: '${vCtrl?[0].x ?? 0}');
    _py1Controller = TextEditingController(text: '${vCtrl?[0].y ?? 0}');
    _px2Controller = TextEditingController(text: '${vCtrl?[1].x ?? 0}');
    _py2Controller = TextEditingController(text: '${vCtrl?[1].y ?? 0}');
    _selectedCurrentRef = part.control?.current;
  }

  @override
  void dispose() {
    _valueController.dispose();
    _px1Controller.dispose();
    _py1Controller.dispose();
    _px2Controller.dispose();
    _py2Controller.dispose();
    super.dispose();
  }

  String _cleanNumString(double v) {
    if (v == v.roundToDouble() && v.abs() < 1e9) {
      return v.round().toString();
    }
    return v.toString();
  }

  void _apply() {
    final part = widget.part;
    if (part.type == PartType.gnd) {
      Navigator.of(context).pop();
      return;
    }

    final parsedVal = double.tryParse(_valueController.text.trim());
    if (parsedVal == null || !parsedVal.isFinite) {
      setState(() => _errorText = 'مقدار عددی نامعتبر است.');
      return;
    }
    if (part.type == PartType.r && parsedVal <= 0) {
      setState(() => _errorText = 'مقدار مقاومت باید بزرگ‌تر از صفر باشد.');
      return;
    }

    SchematicControl? control;
    if (part.type.controlKind == ControlKind.voltage) {
      final x1 = int.tryParse(_px1Controller.text.trim());
      final y1 = int.tryParse(_py1Controller.text.trim());
      final x2 = int.tryParse(_px2Controller.text.trim());
      final y2 = int.tryParse(_py2Controller.text.trim());
      if (x1 == null || y1 == null || x2 == null || y2 == null) {
        setState(() => _errorText = 'مختصات نقاط کنترل باید عدد صحیح باشند.');
        return;
      }
      control = SchematicControl.voltage([
        GridPoint(x1, y1),
        GridPoint(x2, y2),
      ]);
    } else if (part.type.controlKind == ControlKind.current) {
      if (_selectedCurrentRef == null || _selectedCurrentRef!.isEmpty) {
        setState(() => _errorText = 'یک المان مرجع جریان انتخاب کنید.');
        return;
      }
      control = SchematicControl.current(_selectedCurrentRef!);
    }

    try {
      final updated = SchematicPart(
        id: part.id,
        type: part.type,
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
    final unit = formatPartUnit(part.type);
    final currentRefOptions = widget.schematic.parts
        .where((p) => p.type != PartType.gnd)
        .map((p) => p.id)
        .toList();
    final twoPinParts = widget.schematic.parts
        .where((p) => p.type != PartType.gnd && p.id != part.id)
        .toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.tune_rounded, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'ویرایش ${part.id} — ${partTypeShortLabel(part.type)}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  partTypeLabel(part.type),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    'Pins: ${part.pins.map((p) => '(${p.x}, ${p.y})').join(' → ')}',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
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
                        helperText: part.type == PartType.r
                            ? 'مقدار به اهم (مثلاً 2000 برای 2 kΩ)'
                            : part.type == PartType.i
                                ? 'مقدار به آمپر (مثلاً 0.005 برای 5 mA)'
                                : null,
                      ),
                    ),
                  ),
                ],
                if (part.type.controlKind == ControlKind.voltage) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'نقاط کنترل ولتاژ (V+ و V−)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  if (twoPinParts.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final candidate in twoPinParts)
                          ActionChip(
                            label: Text(
                              'دو سر ${candidate.id}',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            onPressed: () {
                              setState(() {
                                _px1Controller.text = '${candidate.pins[0].x}';
                                _py1Controller.text = '${candidate.pins[0].y}';
                                _px2Controller.text = '${candidate.pins[1].x}';
                                _py2Controller.text = '${candidate.pins[1].y}';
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
                          child: TextField(
                            controller: _px1Controller,
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'V+ X',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _py1Controller,
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'V+ Y',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _px2Controller,
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'V− X',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _py2Controller,
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'V− Y',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (part.type.controlKind == ControlKind.current) ...[
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: currentRefOptions.contains(_selectedCurrentRef)
                        ? _selectedCurrentRef
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'المان مرجع جریان',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final id in currentRefOptions)
                        DropdownMenuItem(value: id, child: Text(id)),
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
                if (part.pins.length == 2) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () =>
                        Navigator.of(context).pop(SwapPinsAction(part.id)),
                    icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                    label: const Text('جابه‌جایی پین‌ها (+ / −)'),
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
