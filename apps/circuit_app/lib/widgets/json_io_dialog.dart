import 'package:circuit_core/circuit_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/schematic_editor.dart';
import '../theme/app_tokens.dart';
import '../utils/typography.dart';

Future<Schematic?> showJsonIoDialog(
  BuildContext context, {
  required Schematic currentSchematic,
}) {
  final isWide = MediaQuery.sizeOf(context).width >= 840;
  if (isWide) {
    return showDialog<Schematic>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 680),
          child: _JsonIoContent(
            currentSchematic: currentSchematic,
            isDialog: true,
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<Schematic>(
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
        heightFactor: 0.88,
        child: _JsonIoContent(
          currentSchematic: currentSchematic,
          isDialog: false,
        ),
      ),
    ),
  );
}

class _JsonIoContent extends StatefulWidget {
  const _JsonIoContent({
    required this.currentSchematic,
    required this.isDialog,
  });

  final Schematic currentSchematic;
  final bool isDialog;

  @override
  State<_JsonIoContent> createState() => _JsonIoContentState();
}

class _JsonIoContentState extends State<_JsonIoContent> {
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

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    setState(() {
      _controller.text = text;
      _errorText = null;
    });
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
    final tokens = AppTokens.of(context);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: tokens.surface,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            widget.isDialog ? AppSpacing.lg : 0,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: tokens.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.data_object_rounded,
                      size: 19,
                      color: tokens.onPrimary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'ورود و خروج JSON مدار',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: tokens.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'بستن',
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'می‌توانید JSON مدار فعلی را کپی کنید یا یک JSON معتبر برای بارگذاری جایگزین نمایید.',
                style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
              ),
              const SizedBox(height: AppSpacing.sm),
              Expanded(
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: _controller,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    style: engineeringTextStyle(
                      fontSize: 12,
                      color: tokens.ink,
                    ),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: tokens.surfaceAlt,
                      contentPadding: const EdgeInsets.all(AppSpacing.md),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.field),
                        borderSide: BorderSide(color: tokens.outline),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.field),
                        borderSide: BorderSide(color: tokens.outline),
                      ),
                    ),
                  ),
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _errorText!,
                  style: TextStyle(
                    color: tokens.error,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      TextButton.icon(
                        onPressed: _copyToClipboard,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: tokens.ink,
                        ),
                        icon: Icon(
                          _copied ? Icons.check_rounded : Icons.copy_rounded,
                          size: 18,
                        ),
                        label: Text(_copied ? 'کپی شد' : 'کپی JSON'),
                      ),
                      TextButton.icon(
                        onPressed: _pasteFromClipboard,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: tokens.ink,
                        ),
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        label: const Text('جای‌گذاری'),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        child: const Text('بستن'),
                      ),
                      FilledButton.icon(
                        onPressed: _importJson,
                        icon: const Icon(Icons.file_upload_outlined, size: 18),
                        label: const Text('بارگذاری JSON'),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
