import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sample_circuits.dart';
import '../state/circuit_library_store.dart';
import '../theme/app_tokens.dart';
import '../utils/typography.dart';

/// User choice when opening another circuit while unsaved changes exist.
enum UnsavedChangesDecision { cancel, discardAndOpen, saveAndOpen }

/// Formats a [DateTime] in compact LTR `YYYY-MM-DD HH:mm` local time.
String formatLibraryTimestamp(DateTime dateTime) {
  final local = dateTime.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

/// Prompts the user for a circuit name with inline Persian validation.
Future<String?> showCircuitNameDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String initialValue = '',
  String hintText = 'مثلاً: تقویت‌کننده امیتر مشترک',
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _CircuitNameDialog(
      title: title,
      confirmLabel: confirmLabel,
      initialValue: initialValue,
      hintText: hintText,
    ),
  );
}

class _CircuitNameDialog extends StatefulWidget {
  const _CircuitNameDialog({
    required this.title,
    required this.confirmLabel,
    required this.initialValue,
    required this.hintText,
  });

  final String title;
  final String confirmLabel;
  final String initialValue;
  final String hintText;

  @override
  State<_CircuitNameDialog> createState() => _CircuitNameDialogState();
}

class _CircuitNameDialogState extends State<_CircuitNameDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final error = CircuitLibraryStore.validateName(_controller.text);
    if (error != null) {
      setState(() => _errorText = error);
      return;
    }
    Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(
          widget.title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: SizedBox(
          width: 380,
          child: TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            maxLength: CircuitLibraryStore.maxNameLength,
            decoration: InputDecoration(
              labelText: 'نام مدار',
              hintText: widget.hintText,
              errorText: _errorText,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_errorText != null) {
                setState(() => _errorText = null);
              }
            },
            onSubmitted: (_) => _submit(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('لغو'),
          ),
          FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
        ],
      ),
    );
  }
}

/// Asks the user how to proceed when opening a circuit while unsaved edits exist.
Future<UnsavedChangesDecision> showUnsavedChangesDialog(
  BuildContext context, {
  String? activeCircuitName,
}) async {
  final result = await showDialog<UnsavedChangesDecision>(
    context: context,
    builder: (context) {
      final targetLabel = activeCircuitName != null
          ? 'مدار «$activeCircuitName»'
          : 'مدار فعلی';
      return Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 22),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'تغییرات ذخیره‌نشده',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Text(
              '$targetLabel دارای تغییرات ذخیره‌نشده است. پیش از باز کردن مدار دیگر چه اقدامی انجام شود؟',
              style: const TextStyle(fontSize: 13.5, height: 1.5),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pop(UnsavedChangesDecision.cancel),
              child: const Text('لغو'),
            ),
            OutlinedButton(
              onPressed: () =>
                  Navigator.of(context)
                      .pop(UnsavedChangesDecision.discardAndOpen),
              child: const Text('باز کردن بدون ذخیره'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pop(UnsavedChangesDecision.saveAndOpen),
              child: const Text('ذخیره و باز کردن'),
            ),
          ],
        ),
      );
    },
  );
  return result ?? UnsavedChangesDecision.cancel;
}

/// Asks confirmation before deleting a saved circuit (or corrupt file).
Future<bool> showDeleteCircuitConfirmDialog(
  BuildContext context, {
  required SavedCircuitEntry entry,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.delete_outline_rounded, size: 22),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'تایید حذف مدار',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Text(
            entry.isCorrupt
                ? 'آیا از حذف فایل خراب «${entry.name}» اطمینان دارید؟ این عمل قابل بازگشت نیست.'
                : 'آیا از حذف مدار «${entry.name}» اطمینان دارید؟ این عمل قابل بازگشت نیست.',
            style: const TextStyle(fontSize: 13.5, height: 1.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('لغو'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('حذف'),
          ),
        ],
      ),
    ),
  );
  return confirmed == true;
}

/// Opens the responsive «مدارهای ذخیره‌شده» dialog (desktop) or modal bottom
/// sheet (mobile).
///
/// Returns a [LoadedCircuit] only when the user selects a circuit to open.
Future<LoadedCircuit?> showCircuitLibrarySheet(
  BuildContext context, {
  required CircuitLibraryStore store,
  required Schematic currentSchematic,
  required String? activeCircuitId,
  required String? activeCircuitName,
  required bool hasUnsavedChanges,
  required ValueChanged<SavedCircuitEntry> onSaved,
  required ValueChanged<SavedCircuitEntry> onRenamed,
  required ValueChanged<String> onDeleted,
  VoidCallback? onImportExportJson,
  List<CircuitPreset>? samples,
  ValueChanged<int>? onSampleSelected,
}) {
  final isWide = MediaQuery.sizeOf(context).width >= 840;
  final child = _CircuitLibraryContent(
    store: store,
    currentSchematic: currentSchematic,
    initialActiveId: activeCircuitId,
    initialActiveName: activeCircuitName,
    initialHasUnsavedChanges: hasUnsavedChanges,
    onSaved: onSaved,
    onRenamed: onRenamed,
    onDeleted: onDeleted,
    onImportExportJson: onImportExportJson,
    samples: samples,
    onSampleSelected: onSampleSelected,
    isDialog: isWide,
  );

  if (isWide) {
    return showDialog<LoadedCircuit>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          insetPadding: const EdgeInsets.all(24),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700, maxHeight: 720),
            child: child,
          ),
        ),
      ),
    );
  }

  return showModalBottomSheet<LoadedCircuit>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => Directionality(
      textDirection: TextDirection.rtl,
      child: FractionallySizedBox(heightFactor: 0.90, child: child),
    ),
  );
}

class _CircuitLibraryContent extends StatefulWidget {
  const _CircuitLibraryContent({
    required this.store,
    required this.currentSchematic,
    required this.initialActiveId,
    required this.initialActiveName,
    required this.initialHasUnsavedChanges,
    required this.onSaved,
    required this.onRenamed,
    required this.onDeleted,
    this.onImportExportJson,
    this.samples,
    this.onSampleSelected,
    required this.isDialog,
  });

  final CircuitLibraryStore store;
  final Schematic currentSchematic;
  final String? initialActiveId;
  final String? initialActiveName;
  final bool initialHasUnsavedChanges;
  final ValueChanged<SavedCircuitEntry> onSaved;
  final ValueChanged<SavedCircuitEntry> onRenamed;
  final ValueChanged<String> onDeleted;
  final VoidCallback? onImportExportJson;
  final List<CircuitPreset>? samples;
  final ValueChanged<int>? onSampleSelected;
  final bool isDialog;

  @override
  State<_CircuitLibraryContent> createState() => _CircuitLibraryContentState();
}

class _CircuitLibraryContentState extends State<_CircuitLibraryContent> {
  List<SavedCircuitEntry> _entries = const [];
  bool _loading = true;
  bool _busy = false;
  String? _errorText;
  String? _statusMessage;

  late String? _activeId;
  late String? _activeName;
  late bool _hasUnsavedChanges;

  @override
  void initState() {
    super.initState();
    _activeId = widget.initialActiveId;
    _activeName = widget.initialActiveName;
    _hasUnsavedChanges = widget.initialHasUnsavedChanges;
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      final list = await widget.store.list();
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = 'خطا در خواندن فهرست مدارها: $e';
        _loading = false;
      });
    }
  }

  Future<bool> _saveCurrentInPlace() async {
    if (_activeId == null || _activeName == null) {
      return _saveCurrentAsNew();
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final saved = await widget.store.save(
        id: _activeId,
        name: _activeName!,
        schematic: widget.currentSchematic,
      );
      if (!mounted) return false;
      widget.onSaved(saved);
      setState(() {
        _activeId = saved.id;
        _activeName = saved.name;
        _hasUnsavedChanges = false;
        _statusMessage = 'مدار «${saved.name}» ذخیره شد.';
        _busy = false;
      });
      await _refresh();
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _errorText = 'ذخیره مدار انجام نشد: $e';
        _busy = false;
      });
      return false;
    }
  }

  Future<bool> _saveCurrentAsNew() async {
    final name = await showCircuitNameDialog(
      context,
      title: 'ذخیره با نام جدید',
      confirmLabel: 'ذخیره',
      initialValue: _activeName != null ? '${_activeName!} (جدید)' : '',
    );
    if (!mounted || name == null) return false;

    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final saved = await widget.store.save(
        name: name,
        schematic: widget.currentSchematic,
      );
      if (!mounted) return false;
      widget.onSaved(saved);
      setState(() {
        _activeId = saved.id;
        _activeName = saved.name;
        _hasUnsavedChanges = false;
        _statusMessage = 'مدار «${saved.name}» ذخیره شد.';
        _busy = false;
      });
      await _refresh();
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _errorText = 'ذخیره مدار انجام نشد: $e';
        _busy = false;
      });
      return false;
    }
  }

  Future<void> _openEntry(SavedCircuitEntry entry) async {
    if (entry.isCorrupt) return;

    if (_hasUnsavedChanges) {
      final decision = await showUnsavedChangesDialog(
        context,
        activeCircuitName: _activeName,
      );
      if (!mounted || decision == UnsavedChangesDecision.cancel) return;
      if (decision == UnsavedChangesDecision.saveAndOpen) {
        final savedOk = await _saveCurrentInPlace();
        if (!mounted || !savedOk) return;
      }
    }

    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final loaded = await widget.store.load(entry.id);
      if (!mounted) return;
      Navigator.of(context).pop(loaded);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = 'باز کردن مدار ناموفق بود: $e';
        _busy = false;
      });
      await _refresh();
    }
  }

  Future<void> _renameEntry(SavedCircuitEntry entry) async {
    if (entry.isCorrupt) return;
    final newName = await showCircuitNameDialog(
      context,
      title: 'تغییر نام مدار',
      confirmLabel: 'تغییر نام',
      initialValue: entry.name,
    );
    if (!mounted || newName == null) return;

    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final updated = await widget.store.rename(entry.id, newName);
      if (!mounted) return;
      if (_activeId == updated.id) {
        _activeName = updated.name;
      }
      widget.onRenamed(updated);
      setState(() {
        _statusMessage = 'نام مدار به «${updated.name}» تغییر یافت.';
        _busy = false;
      });
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = 'تغییر نام انجام نشد: $e';
        _busy = false;
      });
    }
  }

  Future<void> _duplicateEntry(SavedCircuitEntry entry) async {
    if (entry.isCorrupt) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final copy = await widget.store.duplicate(entry.id);
      if (!mounted) return;
      setState(() {
        _statusMessage = 'کپی «${copy.name}» ایجاد شد.';
        _busy = false;
      });
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = 'تکثیر مدار انجام نشد: $e';
        _busy = false;
      });
    }
  }

  Future<void> _deleteEntry(SavedCircuitEntry entry) async {
    final confirmed = await showDeleteCircuitConfirmDialog(
      context,
      entry: entry,
    );
    if (!mounted || !confirmed) return;

    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      await widget.store.delete(entry.id);
      if (!mounted) return;
      if (_activeId == entry.id) {
        _activeId = null;
        _activeName = null;
      }
      widget.onDeleted(entry.id);
      setState(() {
        _statusMessage = 'مدار «${entry.name}» حذف شد.';
        _busy = false;
      });
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = 'حذف مدار انجام نشد: $e';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final headerSubtitle = _activeName != null
        ? 'مدار فعال: $_activeName'
        : 'مدار فعلی: بدون عنوان';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, widget.isDialog ? 16 : 4, 12, 10),
          child: Row(
            children: [
              Icon(
                Icons.folder_open_rounded,
                color: colorScheme.primary,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'مدارهای ذخیره‌شده',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          headerSubtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_hasUnsavedChanges)
                          _StatusBadge(
                            label: 'تغییرات ذخیره‌نشده',
                            backgroundColor: tokens.warningContainer,
                            foregroundColor: tokens.warning,
                            borderColor: tokens.warning,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'بستن',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : _saveCurrentInPlace,
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('ذخیره'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _saveCurrentAsNew,
                icon: const Icon(Icons.save_as_outlined, size: 18),
                label: const Text('ذخیره با نام جدید'),
              ),
              if (widget.onImportExportJson != null)
                TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () {
                          final cb = widget.onImportExportJson!;
                          Navigator.of(context).pop();
                          cb();
                        },
                  icon: const Icon(Icons.data_object_rounded, size: 18),
                  label: const Text('ورود / خروج JSON'),
                ),
            ],
          ),
        ),
        if (_errorText != null)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _errorText!,
              style: TextStyle(
                fontSize: 12.5,
                color: colorScheme.onErrorContainer,
              ),
            ),
          ),
        if (_statusMessage != null && _errorText == null)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12.5,
                color: colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  children: [
                    if (widget.samples != null &&
                        widget.samples!.isNotEmpty) ...[
                      Text(
                        'مدارهای نمونه',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: tokens.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (var i = 0; i < widget.samples!.length; i++) ...[
                        _SampleEntryCard(
                          preset: widget.samples![i],
                          onTap: widget.onSampleSelected == null
                              ? null
                              : () {
                                  final cb = widget.onSampleSelected!;
                                  Navigator.of(context).pop();
                                  cb(i);
                                },
                        ),
                        const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        'مدارهای ذخیره‌شده',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: tokens.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (_entries.isEmpty)
                      _buildEmptyState(colorScheme)
                    else
                      for (final entry in _entries) ...[
                        _LibraryEntryCard(
                          entry: entry,
                          isActive: !entry.isCorrupt && entry.id == _activeId,
                          hasUnsavedChanges:
                              !entry.isCorrupt &&
                              entry.id == _activeId &&
                              _hasUnsavedChanges,
                          busy: _busy,
                          onOpen: () => _openEntry(entry),
                          onRename: () => _renameEntry(entry),
                          onDuplicate: () => _duplicateEntry(entry),
                          onDelete: () => _deleteEntry(entry),
                        ),
                        const SizedBox(height: 10),
                      ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(ColorScheme colorScheme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.inventory_2_outlined,
              size: 44,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 12),
            const Text(
              'هنوز مداری ذخیره نشده است.',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'برای نگهداری آفلاین مدار فعلی، روی «ذخیره با نام جدید» بزنید.',
              style: TextStyle(
                fontSize: 12.5,
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _LibraryEntryCard extends StatelessWidget {
  const _LibraryEntryCard({
    required this.entry,
    required this.isActive,
    required this.hasUnsavedChanges,
    required this.busy,
    required this.onOpen,
    required this.onRename,
    required this.onDuplicate,
    required this.onDelete,
  });

  final SavedCircuitEntry entry;
  final bool isActive;
  final bool hasUnsavedChanges;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onRename;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final borderColor = entry.isCorrupt
        ? colorScheme.error.withValues(alpha: 0.6)
        : isActive
        ? colorScheme.primary.withValues(alpha: 0.7)
        : colorScheme.outlineVariant;
    final bgColor = entry.isCorrupt
        ? colorScheme.errorContainer.withValues(alpha: 0.25)
        : isActive
        ? colorScheme.primaryContainer.withValues(alpha: 0.25)
        : colorScheme.surface;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                entry.isCorrupt
                    ? Icons.warning_amber_rounded
                    : Icons.electrical_services_rounded,
                size: 20,
                color: entry.isCorrupt
                    ? colorScheme.error
                    : colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          entry.name,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (entry.isCorrupt)
                          _StatusBadge(
                            label: 'فایل خراب',
                            backgroundColor: colorScheme.errorContainer,
                            foregroundColor: colorScheme.onErrorContainer,
                            borderColor: colorScheme.error,
                          ),
                        if (isActive)
                          _StatusBadge(
                            label: 'فعال',
                            backgroundColor: colorScheme.primaryContainer,
                            foregroundColor: colorScheme.onPrimaryContainer,
                            borderColor: colorScheme.primary,
                          ),
                        if (hasUnsavedChanges)
                          _StatusBadge(
                            label: 'تغییرات ذخیره‌نشده',
                            backgroundColor: tokens.warningContainer,
                            foregroundColor: tokens.warning,
                            borderColor: tokens.warning,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (entry.isCorrupt) ...[
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'شناسه:',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              entry.id,
                              style: engineeringTextStyle(
                                fontSize: 11.5,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (entry.errorMessage != null &&
                          entry.errorMessage!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          entry.errorMessage!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colorScheme.error,
                          ),
                        ),
                      ],
                    ] else
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _MetaPair(
                            label: 'المان',
                            value: '${entry.partCount}',
                          ),
                          _MetaPair(
                            label: 'پرسش',
                            value: '${entry.queryCount}',
                          ),
                          _MetaPair(
                            label: 'به‌روزرسانی',
                            value: formatLibraryTimestamp(entry.updatedAt),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!entry.isCorrupt) ...[
                FilledButton.tonalIcon(
                  onPressed: busy ? null : onOpen,
                  icon: const Icon(Icons.folder_open_rounded, size: 17),
                  label: const Text('باز کردن'),
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.surfaceAlt,
                    foregroundColor: tokens.ink,
                    disabledBackgroundColor: tokens.surfaceAlt,
                    disabledForegroundColor: tokens.inkMuted,
                    minimumSize: const Size(48, 48),
                    textStyle: const TextStyle(
                      fontFamily: kPersianFontFamily,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                ),
                IconButton(
                  tooltip: 'تغییر نام',
                  icon: const Icon(
                    Icons.drive_file_rename_outline_rounded,
                    size: 20,
                  ),
                  onPressed: busy ? null : onRename,
                  style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                ),
                IconButton(
                  tooltip: 'تکثیر',
                  icon: const Icon(Icons.copy_rounded, size: 19),
                  onPressed: busy ? null : onDuplicate,
                  style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                ),
              ] else ...[
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    formatLibraryTimestamp(entry.updatedAt),
                    style: engineeringTextStyle(
                      fontSize: 11.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              IconButton(
                tooltip: 'حذف',
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: colorScheme.error,
                ),
                onPressed: busy ? null : onDelete,
                style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SampleEntryCard extends StatelessWidget {
  const _SampleEntryCard({required this.preset, this.onTap});

  final CircuitPreset preset;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Material(
      color: tokens.surface,
      borderRadius: BorderRadius.circular(AppRadius.field),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.field),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.field),
            border: Border.all(color: tokens.outline),
          ),
          child: Row(
            children: [
              Icon(Icons.bolt_rounded, size: 20, color: tokens.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preset.title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preset.category,
                      style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_left_rounded,
                size: 20,
                color: tokens.inkMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaPair extends StatelessWidget {
  const _MetaPair({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '$label: ',
          style: TextStyle(fontSize: 11.5, color: colorScheme.onSurfaceVariant),
        ),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            value,
            style: engineeringTextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.borderColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor.withValues(alpha: 0.5)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: foregroundColor,
        ),
      ),
    );
  }
}
