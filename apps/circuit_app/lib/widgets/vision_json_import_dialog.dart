import 'dart:convert';
import 'dart:io';

import 'package:circuit_vision/circuit_vision.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';

import '../utils/typography.dart';

/// Opens a lightweight debug-only dialog to import a [VisionInput] from pasted
/// JSON text or a local file path. Returns `null` if cancelled or outside debug
/// builds.
Future<VisionInput?> showVisionJsonImportDialog(BuildContext context) {
  if (!kDebugMode) {
    return Future<VisionInput?>.value(null);
  }
  return showDialog<VisionInput>(
    context: context,
    builder: (context) => const _VisionJsonImportDialog(),
  );
}

class _VisionJsonImportDialog extends StatefulWidget {
  const _VisionJsonImportDialog();

  @override
  State<_VisionJsonImportDialog> createState() =>
      _VisionJsonImportDialogState();
}

class _VisionJsonImportDialogState extends State<_VisionJsonImportDialog> {
  final TextEditingController _pathController = TextEditingController();
  final TextEditingController _jsonController = TextEditingController();
  String? _errorText;
  bool _readingFile = false;

  @override
  void dispose() {
    _pathController.dispose();
    _jsonController.dispose();
    super.dispose();
  }

  Future<void> _loadFromFile() async {
    if (!kDebugMode) return;
    final path = _pathController.text.trim();
    if (path.isEmpty) {
      setState(() => _errorText = 'مسیر فایل JSON را وارد کنید.');
      return;
    }
    setState(() {
      _readingFile = true;
      _errorText = null;
    });
    try {
      final file = File(path);
      if (!await file.exists()) {
        if (!mounted) return;
        setState(() {
          _readingFile = false;
          _errorText = 'فایل مورد نظر یافت نشد.';
        });
        return;
      }
      final content = await file.readAsString();
      if (!mounted) return;
      setState(() {
        _jsonController.text = content;
        _readingFile = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _readingFile = false;
        _errorText = 'خطا در خواندن فایل: $e';
      });
    }
  }

  void _import() {
    final raw = _jsonController.text.trim();
    if (raw.isEmpty) {
      setState(() => _errorText = 'متن JSON خالی است.');
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      final input = VisionInput.fromJson(decoded);
      Navigator.of(context).pop(input);
    } on FormatException catch (e) {
      setState(() => _errorText = 'ساختار VisionInput نامعتبر است: ${e.message}');
    } catch (e) {
      setState(() => _errorText = 'خطا در پردازش JSON: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.bug_report_outlined, size: 22),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'ورود JSON تشخیص (فقط دیباگ)',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'مسیر یک فایل JSON محلی را وارد کنید یا متن JSON با نسخه 1 را اینجا بچسبانید.',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(
                          controller: _pathController,
                          style: engineeringTextStyle(fontSize: 12),
                          decoration: const InputDecoration(
                            labelText: 'File path (.json)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _readingFile ? null : _loadFromFile,
                      child: const Text('خواندن'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 220,
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(
                      controller: _jsonController,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      style: engineeringTextStyle(fontSize: 11.5),
                      decoration: const InputDecoration(
                        hintText: '{"version": 1, "width": 640, "height": 480, ...}',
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
                      color: colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: _import,
            child: const Text('بارگذاری'),
          ),
        ],
      ),
    );
  }
}
