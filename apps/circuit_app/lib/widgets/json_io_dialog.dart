import 'package:circuit_core/circuit_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/schematic_editor.dart';

Future<Schematic?> showJsonIoDialog(
  BuildContext context, {
  required Schematic currentSchematic,
}) {
  return showDialog<Schematic>(
    context: context,
    builder: (context) => _JsonIoDialog(currentSchematic: currentSchematic),
  );
}

class _JsonIoDialog extends StatefulWidget {
  const _JsonIoDialog({required this.currentSchematic});

  final Schematic currentSchematic;

  @override
  State<_JsonIoDialog> createState() => _JsonIoDialogState();
}

class _JsonIoDialogState extends State<_JsonIoDialog> {
  late final TextEditingController _controller;
  String? _errorText;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: SchematicEditor.toPrettyJson(widget.currentSchematic),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _copyToClipboard() async {
    await Clipboard.setData(ClipboardData(text: _controller.text));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    setState(() => _copied = false);
  }

  void _importJson() {
    try {
      final parsed = SchematicEditor.fromJsonString(_controller.text);
      Navigator.of(context).pop(parsed);
    } on FormatException catch (e) {
      setState(() => _errorText = 'خطای ساختار JSON: ${e.message}');
    } catch (e) {
      setState(() => _errorText = 'ورودی نامعتبر: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.data_object_rounded, size: 22),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'ورود و خروج JSON مدار',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'می‌توانید JSON مدار فعلی را کپی کنید یا یک JSON معتبر برای بارگذاری جایگزین نمایید.',
                style: TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 280,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: _controller,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.all(10),
                    ),
                  ),
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorText!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: _copyToClipboard,
            icon: Icon(
              _copied ? Icons.check_rounded : Icons.copy_rounded,
              size: 18,
            ),
            label: Text(_copied ? 'کپی شد' : 'کپی JSON'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('بستن'),
          ),
          FilledButton.icon(
            onPressed: _importJson,
            icon: const Icon(Icons.file_upload_outlined, size: 18),
            label: const Text('بارگذاری JSON'),
          ),
        ],
      ),
    );
  }
}
