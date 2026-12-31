import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sample_circuits.dart';
import '../state/circuit_analysis.dart';
import '../state/circuit_library_store.dart';
import '../state/schematic_editor.dart';
import '../utils/equation_formatter.dart';
import '../utils/typography.dart';
import '../widgets/circuit_library_sheet.dart';
import '../widgets/editor_toolbar.dart';
import '../widgets/error_banner.dart';
import '../widgets/explanation_panel.dart';
import '../widgets/json_io_dialog.dart';
import '../widgets/part_inspector_dialog.dart';
import '../widgets/query_manager_sheet.dart';
import '../widgets/results_panel.dart';
import '../widgets/schematic_canvas.dart';
import '../widgets/what_if_sheet.dart';
import 'vision_line_scan_screen.dart';
import 'vision_review_screen.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({super.key, this.libraryStore});

  final CircuitLibraryStore? libraryStore;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  late final CircuitLibraryStore _libraryStore;
  late int _selectedPresetIndex;
  late Schematic _schematic;
  late Schematic _savedSnapshot;
  late CircuitAnalysisResult _analysis;
  final List<Schematic> _undoStack = [];

  String? _activeCircuitId;
  String? _activeCircuitName;

  bool _editMode = false;
  EditorTool _activeTool = EditorTool.select;
  bool _hasCustomEdits = false;
  bool _showNodeBadges = true;
  bool _showReferenceArrows = true;

  String? _selectedPartId;
  int? _activeStepIndex;
  int _canvasFitVersion = 0;
  Set<String> _highlightedPartIds = const {};
  Set<String> _highlightedNodes = const {};

  bool get _hasUnsavedChanges => _schematic != _savedSnapshot;

  @override
  void initState() {
    super.initState();
    _libraryStore = widget.libraryStore ?? CircuitLibraryStore();
    _selectedPresetIndex = 0;
    _schematic = sampleCircuits[0].schematic;
    _savedSnapshot = _schematic;
    _analysis = CircuitAnalysisResult.analyze(_schematic);
  }

  void _applySchematic(
    Schematic next, {
    bool recordUndo = true,
    bool refitCanvas = false,
  }) {
    setState(() {
      if (recordUndo) {
        _undoStack.add(_schematic);
        if (_undoStack.length > 40) {
          _undoStack.removeAt(0);
        }
      }
      _schematic = next;
      _hasCustomEdits = true;
      if (refitCanvas) {
        _canvasFitVersion++;
      }
      _analysis = CircuitAnalysisResult.analyze(_schematic);
      _activeStepIndex = null;
      if (_selectedPartId != null &&
          !_schematic.parts.any((p) => p.id == _selectedPartId)) {
        _selectedPartId = null;
        _highlightedPartIds = const {};
      }
    });
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final previous = _undoStack.removeLast();
    setState(() {
      _schematic = previous;
      _analysis = CircuitAnalysisResult.analyze(_schematic);
      _clearHighlights();
    });
  }

  void _selectPreset(int index) {
    final preset = sampleCircuits[index];
    setState(() {
      _undoStack.clear();
      _selectedPresetIndex = index;
      _hasCustomEdits = false;
      _activeCircuitId = null;
      _activeCircuitName = null;
      _schematic = preset.schematic;
      _savedSnapshot = preset.schematic;
      _canvasFitVersion++;
      _analysis = CircuitAnalysisResult.analyze(_schematic);
      _clearHighlights();
    });
  }

  Future<void> _quickSave() async {
    try {
      final SavedCircuitEntry saved;
      if (_activeCircuitId != null && _activeCircuitName != null) {
        saved = await _libraryStore.save(
          id: _activeCircuitId,
          name: _activeCircuitName!,
          schematic: _schematic,
        );
      } else {
        final name = await showCircuitNameDialog(
          context,
          title: 'ذخیره با نام جدید',
          confirmLabel: 'ذخیره',
        );
        if (!mounted || name == null) return;
        saved = await _libraryStore.save(
          name: name,
          schematic: _schematic,
        );
      }
      if (!mounted) return;
      setState(() {
        _activeCircuitId = saved.id;
        _activeCircuitName = saved.name;
        _savedSnapshot = _schematic;
      });
      _showSnack('مدار «${saved.name}» ذخیره شد.');
    } catch (e) {
      _showSnack('ذخیره مدار انجام نشد: $e', isError: true);
    }
  }

  Future<void> _openLibrary() async {
    final loaded = await showCircuitLibrarySheet(
      context,
      store: _libraryStore,
      currentSchematic: _schematic,
      activeCircuitId: _activeCircuitId,
      activeCircuitName: _activeCircuitName,
      hasUnsavedChanges: _hasUnsavedChanges,
      onSaved: (entry) {
        if (!mounted) return;
        setState(() {
          _activeCircuitId = entry.id;
          _activeCircuitName = entry.name;
          _savedSnapshot = _schematic;
        });
      },
      onRenamed: (entry) {
        if (!mounted || _activeCircuitId != entry.id) return;
        setState(() => _activeCircuitName = entry.name);
      },
      onDeleted: (deletedId) {
        if (!mounted || _activeCircuitId != deletedId) return;
        setState(() {
          _activeCircuitId = null;
          _activeCircuitName = null;
        });
      },
      onImportExportJson: _openJsonIo,
    );
    if (!mounted || loaded == null) return;
    setState(() {
      _undoStack.clear();
      _schematic = loaded.schematic;
      _savedSnapshot = loaded.schematic;
      _activeCircuitId = loaded.entry.id;
      _activeCircuitName = loaded.entry.name;
      _hasCustomEdits = true;
      _canvasFitVersion++;
      _analysis = CircuitAnalysisResult.analyze(_schematic);
      _clearHighlights();
    });
    _showSnack('مدار «${loaded.entry.name}» باز شد.');
  }

  void _clearCircuit() {
    _applySchematic(SchematicEditor.empty(), refitCanvas: true);
    _showSnack('طرحواره پاک شد. یک مدار جدید ترسیم کنید.');
  }

  void _clearHighlights() {
    _selectedPartId = null;
    _activeStepIndex = null;
    _highlightedPartIds = const {};
    _highlightedNodes = const {};
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  SchematicPart? _findPart(String? id) {
    if (id == null) return null;
    for (final p in _schematic.parts) {
      if (p.id == id) return p;
    }
    return null;
  }

  void _handlePartSelected(String? partId) {
    setState(() {
      _selectedPartId = partId;
      _activeStepIndex = null;
      _highlightedPartIds = partId != null ? {partId} : const {};
      _highlightedNodes = const {};
    });
  }

  void _handleNodeSelected(String? node) {
    setState(() {
      _selectedPartId = null;
      _activeStepIndex = null;
      _highlightedPartIds = const {};
      _highlightedNodes = node != null ? {node} : const {};
    });
  }

  void _handleStepSelected(int? index, ExplainStep? step) {
    setState(() {
      _activeStepIndex = index;
      _selectedPartId = null;
      if (step == null) {
        _highlightedPartIds = const {};
        _highlightedNodes = const {};
      } else {
        _highlightedPartIds = step.elements.toSet();
        _highlightedNodes = step.nodes.toSet();
      }
    });
  }

  void _handleGroundPlaced(GridPoint point) {
    try {
      final res = SchematicEditor.addPart(
        _schematic,
        type: PartType.gnd,
        pins: [point],
      );
      _applySchematic(res.schematic);
      _handlePartSelected(res.part.id);
    } on FormatException catch (e) {
      _showSnack(e.message, isError: true);
    }
  }

  void _handleTwoPinPartPlaced(PartType type, GridPoint start, GridPoint end) {
    try {
      final res = SchematicEditor.addPart(
        _schematic,
        type: type,
        pins: [start, end],
      );
      _applySchematic(res.schematic);
      _handlePartSelected(res.part.id);
    } on FormatException catch (e) {
      _showSnack(e.message, isError: true);
    }
  }

  void _handleWireCompleted(List<GridPoint> path) {
    _applySchematic(SchematicEditor.addWire(_schematic, path));
  }

  void _handleDeleteAt(
    Offset canvasPos,
    GridPoint gridPoint,
    SchematicPart? part,
    int? wireIndex,
  ) {
    if (part != null) {
      _deletePart(part.id);
      return;
    }
    if (wireIndex != null) {
      _applySchematic(SchematicEditor.removeWireAt(_schematic, wireIndex));
      _showSnack('سیم حذف شد.');
    }
  }

  Future<void> _deletePart(String partId) async {
    final impact = SchematicEditor.analyzeDeletion(_schematic, partId);
    if (!impact.hasReferences) {
      _applySchematic(SchematicEditor.removePart(_schematic, partId));
      _showSnack('المان $partId حذف شد.');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 22),
              SizedBox(width: 8),
              Text('تایید حذف المان وابسته‌دار', style: TextStyle(fontSize: 16)),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'با حذف "$partId"، موارد زیر که به آن ارجاع می‌دهند نیز حذف خواهند شد:',
                  style: const TextStyle(fontSize: 13),
                ),
                if (impact.dependentPartIds.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'منابع وابسته:',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                  const SizedBox(height: 4),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final id in impact.dependentPartIds)
                          Chip(
                            label: Text(id, style: const TextStyle(fontSize: 12)),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ),
                ],
                if (impact.affectedQueries.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'پرسش‌های مدار:',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                  const SizedBox(height: 4),
                  for (final q in impact.affectedQueries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '• ${queryKindLabel(q.kind)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              formatSchematicQuerySpec(q),
                              style: engineeringTextStyle(
                                fontSize: 11.5,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              child: const Text('حذف همه موارد مرتبط'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || confirmed != true) return;
    _applySchematic(SchematicEditor.removePartCascade(_schematic, partId));
    _showSnack('المان $partId و ارجاع‌های مرتبط با آن حذف شدند.');
  }

  Future<void> _openPartInspector(SchematicPart part) async {
    final action = await showPartInspectorDialog(
      context,
      schematic: _schematic,
      part: part,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case UpdatePartAction(:final part):
        _applySchematic(SchematicEditor.updatePart(_schematic, part));
      case DeletePartAction(:final partId):
        _deletePart(partId);
      case SwapPinsAction(:final partId):
        _applySchematic(SchematicEditor.swapPartPins(_schematic, partId));
    }
  }

  Future<void> _openJsonIo() async {
    final imported = await showJsonIoDialog(
      context,
      currentSchematic: _schematic,
    );
    if (!mounted || imported == null) return;
    _applySchematic(imported, refitCanvas: true);
    _showSnack('مدار از JSON بارگذاری و تحلیل شد.');
  }

  Future<void> _openVisionReview() async {
    final imported = await Navigator.of(context).push<Schematic>(
      MaterialPageRoute(
        builder: (context) => const VisionReviewScreen(),
      ),
    );
    if (!mounted || imported == null) return;
    _applySchematic(imported, recordUndo: true, refitCanvas: true);
    _showSnack('پیش‌نویس تشخیص تصویر به مدار اعمال شد.');
  }

  Future<void> _openVisionLineScan() async {
    final imported = await Navigator.of(context).push<Schematic>(
      MaterialPageRoute(
        builder: (context) => const VisionLineScanScreen(),
      ),
    );
    if (!mounted || imported == null) return;
    _applySchematic(imported, recordUndo: true, refitCanvas: true);
    _showSnack('پیش‌نویس تشخیص تصویر به مدار اعمال شد.');
  }

  Future<void> _openVisionChooser() async {
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    Widget buildOptions(BuildContext sheetContext) {
      final colorScheme = Theme.of(sheetContext).colorScheme;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            key: const Key('vision_chooser_v2a'),
            leading: Icon(
              Icons.fact_check_outlined,
              color: colorScheme.primary,
            ),
            title: const Text(
              'بازبینی بینایی (V2a)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'بررسی، ویرایش و اعمال پیش‌نویس تشخیص‌شده (JSON)',
              style: TextStyle(fontSize: 12),
            ),
            onTap: () => Navigator.of(sheetContext).pop('v2a'),
          ),
          const Divider(height: 1),
          ListTile(
            key: const Key('vision_chooser_v2b'),
            leading: Icon(
              Icons.add_a_photo_outlined,
              color: colorScheme.primary,
            ),
            title: const Text(
              'اسکن تصویر و استخراج خطوط (V2b)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'انتخاب عکس، برش، پیش‌نمایش باینری/مورفولوژی و استخراج خطوط سیم',
              style: TextStyle(fontSize: 12),
            ),
            onTap: () => Navigator.of(sheetContext).pop('v2b'),
          ),
        ],
      );
    }

    final choice = isWide
        ? await showDialog<String>(
            context: context,
            builder: (dialogContext) => Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                title: const Row(
                  children: [
                    Icon(Icons.document_scanner_outlined, size: 22),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'اسکن مدار (آزمایشی)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: 380,
                  child: Material(
                    color: Colors.transparent,
                    child: buildOptions(dialogContext),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('بستن'),
                  ),
                ],
              ),
            ),
          )
        : await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            useSafeArea: true,
            builder: (sheetContext) => Directionality(
              textDirection: TextDirection.rtl,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        'اسکن مدار (آزمایشی)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    buildOptions(sheetContext),
                  ],
                ),
              ),
            ),
          );

    if (!mounted || choice == null) return;
    if (choice == 'v2a') {
      await _openVisionReview();
    } else if (choice == 'v2b') {
      await _openVisionLineScan();
    }
  }

  bool get _canOpenWhatIf =>
      _analysis.isValid &&
      _schematic.parts.any((p) => p.type != PartType.gnd && p.value != null);

  String? get _whatIfDisabledReason {
    if (!_analysis.isValid) {
      return _analysis.errorTitle ?? 'مدار پایه قابل حل نیست.';
    }
    if (!_schematic.parts.any((p) => p.type != PartType.gnd && p.value != null)) {
      return 'هیچ المان عددی برای مقایسه وجود ندارد.';
    }
    return null;
  }

  Future<void> _openWhatIf() async {
    if (!_canOpenWhatIf) return;
    final baselineSchematic = _schematic;
    final baselineAnalysis = _analysis;
    final updated = await showWhatIfComparison(
      context,
      baselineSchematic: baselineSchematic,
      baselineAnalysis: baselineAnalysis,
    );
    if (!mounted || updated == null) return;
    _applySchematic(updated);
    _showSnack('تغییرات مقایسه به مدار اعمال شد.');
  }

  Future<void> _openQueryManager() async {
    await showQueryManagerSheet(
      context,
      schematic: _schematic,
      onAdd: (query) => _applySchematic(
        SchematicEditor.addQuery(_schematic, query),
      ),
      onUpdate: (index, query) => _applySchematic(
        SchematicEditor.updateQueryAt(_schematic, index, query),
      ),
      onDelete: (index) => _applySchematic(
        SchematicEditor.removeQueryAt(_schematic, index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preset = sampleCircuits[_selectedPresetIndex];
    final colorScheme = Theme.of(context).colorScheme;
    final isCompactAppBar = MediaQuery.sizeOf(context).width < 600;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: isCompactAppBar ? 12 : null,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.electrical_services_rounded,
              size: isCompactAppBar ? 20 : 22,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                isCompactAppBar
                    ? 'تحلیلگر مدار'
                    : 'تحلیلگر آموزشی مدارهای الکتریکی',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isCompactAppBar ? 16 : 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        actions: isCompactAppBar
            ? [
                IconButton(
                  tooltip: _editMode ? 'خروج از حالت ویرایش' : 'ویرایش مدار',
                  isSelected: _editMode,
                  selectedIcon: const Icon(Icons.edit_rounded, size: 20),
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  style: IconButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    tapTargetSize: MaterialTapTargetSize.padded,
                    backgroundColor: _editMode
                        ? colorScheme.secondaryContainer
                        : Colors.transparent,
                    foregroundColor: _editMode
                        ? colorScheme.onSecondaryContainer
                        : colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () => setState(() {
                    _editMode = !_editMode;
                    if (!_editMode) _activeTool = EditorTool.select;
                  }),
                ),
                IconButton(
                  tooltip: 'ذخیره',
                  style: IconButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.save_rounded, size: 20),
                      if (_hasUnsavedChanges && _activeCircuitId != null)
                        Positioned(
                          top: -1,
                          right: -1,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: const Color(0xFFD97706),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colorScheme.surface,
                                width: 1.2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  onPressed: _quickSave,
                ),
                IconButton(
                  tooltip: 'مدارهای ذخیره‌شده',
                  style: IconButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  icon: const Icon(Icons.folder_open_rounded, size: 20),
                  onPressed: _openLibrary,
                ),
                PopupMenuButton<String>(
                  tooltip: 'گزینه‌های بیشتر',
                  icon: const Icon(Icons.more_vert_rounded),
                  style: IconButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  onSelected: (value) {
                    if (value == 'vision_scan') {
                      _openVisionChooser();
                    } else if (value == 'toggle_arrows') {
                      setState(
                        () => _showReferenceArrows = !_showReferenceArrows,
                      );
                    } else if (value == 'toggle_badges') {
                      setState(() => _showNodeBadges = !_showNodeBadges);
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem<String>(
                      value: 'vision_scan',
                      child: Row(
                        children: [
                          Icon(Icons.document_scanner_outlined, size: 20),
                          SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              'اسکن مدار (آزمایشی)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem<String>(
                      value: 'toggle_arrows',
                      child: Row(
                        children: [
                          Icon(
                            _showReferenceArrows
                                ? Icons.trending_flat_rounded
                                : Icons.horizontal_rule_rounded,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              _showReferenceArrows
                                  ? 'مخفی کردن پیکان‌های مرجع'
                                  : 'نمایش پیکان‌های مرجع',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'toggle_badges',
                      child: Row(
                        children: [
                          Icon(
                            _showNodeBadges
                                ? Icons.label_off_outlined
                                : Icons.label_rounded,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              _showNodeBadges
                                  ? 'مخفی کردن ولتاژ گره‌ها'
                                  : 'نمایش ولتاژ گره‌ها',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 4),
              ]
            : [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: _editMode
                      ? FilledButton.tonalIcon(
                          onPressed: () => setState(() {
                            _editMode = false;
                            _activeTool = EditorTool.select;
                          }),
                          icon: const Icon(Icons.edit_rounded, size: 17),
                          label: const Text('حالت ویرایش'),
                        )
                      : OutlinedButton.icon(
                          onPressed: () => setState(() => _editMode = true),
                          icon: const Icon(Icons.edit_outlined, size: 17),
                          label: const Text('ویرایش مدار'),
                        ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: _activeCircuitName != null
                      ? (_hasUnsavedChanges
                          ? 'ذخیره تغییرات «$_activeCircuitName»'
                          : 'ذخیره «$_activeCircuitName»')
                      : 'ذخیره',
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.save_rounded),
                      if (_hasUnsavedChanges && _activeCircuitId != null)
                        Positioned(
                          top: -1,
                          right: -1,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: const Color(0xFFD97706),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colorScheme.surface,
                                width: 1.2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  onPressed: _quickSave,
                ),
                IconButton(
                  tooltip: 'مدارهای ذخیره‌شده',
                  icon: const Icon(Icons.folder_open_rounded),
                  onPressed: _openLibrary,
                ),
                IconButton(
                  tooltip: 'اسکن مدار (آزمایشی)',
                  icon: const Icon(Icons.document_scanner_outlined),
                  onPressed: _openVisionChooser,
                ),
                IconButton(
                  tooltip: _showReferenceArrows
                      ? 'مخفی کردن پیکان‌های مرجع'
                      : 'نمایش پیکان‌های مرجع',
                  isSelected: _showReferenceArrows,
                  selectedIcon: const Icon(Icons.trending_flat_rounded),
                  icon: const Icon(Icons.horizontal_rule_rounded),
                  onPressed: () => setState(
                    () => _showReferenceArrows = !_showReferenceArrows,
                  ),
                ),
                IconButton(
                  tooltip: _showNodeBadges
                      ? 'مخفی کردن ولتاژ گره‌ها'
                      : 'نمایش ولتاژ گره‌ها',
                  icon: Icon(
                    _showNodeBadges
                        ? Icons.label_rounded
                        : Icons.label_off_outlined,
                  ),
                  onPressed: () =>
                      setState(() => _showNodeBadges = !_showNodeBadges),
                ),
                const SizedBox(width: 4),
              ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 900;
          final isNarrow = constraints.maxWidth < 600;
          if (isWide) {
            return _buildWideLayout(preset);
          }
          return _buildNarrowLayout(preset, isNarrow: isNarrow);
        },
      ),
    );
  }

  Widget _buildTopStrips({required bool isNarrow}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          padding: isNarrow
              ? const EdgeInsets.symmetric(horizontal: 8, vertical: 6)
              : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            border: Border(
              bottom: BorderSide(color: colorScheme.outlineVariant),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (!isNarrow) ...[
                  Text(
                    'مدارهای نمونه:',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                for (var i = 0; i < sampleCircuits.length; i++)
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: isNarrow ? 6 : 8),
                    child: ChoiceChip(
                      label: Text(
                        sampleCircuits[i].title,
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: !_hasCustomEdits && i == _selectedPresetIndex,
                      onSelected: (_) => _selectPreset(i),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_editMode)
          EditorToolbar(
            activeTool: _activeTool,
            onToolSelected: (tool) => setState(() => _activeTool = tool),
            canUndo: _undoStack.isNotEmpty,
            onUndo: _undo,
            onClear: _clearCircuit,
            onImportExportJson: _openJsonIo,
            onManageQueries: _openQueryManager,
          ),
      ],
    );
  }

  Widget _buildCanvasArea(CircuitPreset preset, {required bool isNarrow}) {
    final selectedPart = _findPart(_selectedPartId);
    final showSecondaryMissingControl = _analysis.missingValueIds.isNotEmpty &&
        _analysis.missingControlIds.isNotEmpty;
    return Padding(
      padding: EdgeInsets.all(isNarrow ? 8 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_analysis.isValid) ...[
            ErrorBanner(
              title: _analysis.errorTitle ?? 'خطا در تحلیل مدار',
              message: _analysis.errorMessage ?? '',
              involvedIds: _analysis.involvedIds,
              secondaryLabel: showSecondaryMissingControl
                  ? 'منابع وابسته بدون مرجع کنترل:'
                  : null,
              secondaryIds: showSecondaryMissingControl
                  ? _analysis.missingControlIds
                  : const [],
            ),
            SizedBox(height: isNarrow ? 8 : 10),
          ],
          Expanded(
            child: SchematicCanvas(
              schematic: _schematic,
              nodeOfPoint: _analysis.conversion?.nodeOfPoint,
              solution: _analysis.solution,
              selectedPartId: _selectedPartId,
              highlightedPartIds: _highlightedPartIds,
              highlightedNodes: _highlightedNodes,
              errorIds: _analysis.involvedIds.toSet(),
              activeTool: _activeTool,
              editMode: _editMode,
              showNodeBadges: _showNodeBadges,
              showReferenceArrows: _showReferenceArrows,
              fitKey: _canvasFitVersion,
              onPartSelected: _handlePartSelected,
              onNodeSelected: _handleNodeSelected,
              onGridTap: _handleGroundPlaced,
              onWireCompleted: _handleWireCompleted,
              onDeleteAt: _handleDeleteAt,
              onTwoPinPartPlaced: _handleTwoPinPartPlaced,
            ),
          ),
          SizedBox(height: isNarrow ? 6 : 8),
          if (selectedPart != null)
            _SelectedPartBar(
              part: selectedPart,
              onEdit: () => _openPartInspector(selectedPart),
              onSwap: selectedPart.type.pinCount == 2
                  ? () => _applySchematic(
                        SchematicEditor.swapPartPins(_schematic, selectedPart.id),
                      )
                  : null,
              onDelete: () => _deletePart(selectedPart.id),
              onDismiss: () => _handlePartSelected(null),
            )
          else
            _PresetInfoBar(
              preset: preset,
              isCustom: _hasCustomEdits,
              savedCircuitName: _activeCircuitName,
              hasUnsavedChanges: _hasUnsavedChanges,
            ),
        ],
      ),
    );
  }

  Widget _buildInspectorTabs() {
    final colorScheme = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Material(
            color: colorScheme.surfaceContainerLow,
            child: const TabBar(
              tabs: [
                Tab(
                  icon: Icon(Icons.table_chart_outlined, size: 18),
                  text: 'نتایج عددی',
                ),
                Tab(
                  icon: Icon(Icons.school_outlined, size: 18),
                  text: 'حل تشریحی',
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                ResultsPanel(
                  analysis: _analysis,
                  queryCount: _schematic.queries.length,
                  selectedPartId: _selectedPartId,
                  highlightedNodes: _highlightedNodes,
                  onPartTap: _handlePartSelected,
                  onNodeTap: _handleNodeSelected,
                  onManageQueries: _openQueryManager,
                  onOpenWhatIf: _canOpenWhatIf ? _openWhatIf : null,
                  whatIfDisabledReason: _whatIfDisabledReason,
                ),
                ExplanationPanel(
                  analysis: _analysis,
                  activeStepIndex: _activeStepIndex,
                  onStepSelected: _handleStepSelected,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWideLayout(CircuitPreset preset) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        _buildTopStrips(isNarrow: false),
        Expanded(
          child: Row(
            children: [
              Expanded(child: _buildCanvasArea(preset, isNarrow: false)),
              Container(
                width: 430,
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  border: BorderDirectional(
                    start: BorderSide(color: colorScheme.outlineVariant),
                  ),
                ),
                child: _buildInspectorTabs(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNarrowLayout(CircuitPreset preset, {required bool isNarrow}) {
    final colorScheme = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          _buildTopStrips(isNarrow: isNarrow),
          Material(
            color: colorScheme.surfaceContainerLow,
            child: const TabBar(
              tabs: [
                Tab(icon: Icon(Icons.schema_outlined, size: 18), text: 'طرحواره'),
                Tab(
                  icon: Icon(Icons.table_chart_outlined, size: 18),
                  text: 'نتایج',
                ),
                Tab(
                  icon: Icon(Icons.school_outlined, size: 18),
                  text: 'حل تشریحی',
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildCanvasArea(preset, isNarrow: isNarrow),
                ResultsPanel(
                  analysis: _analysis,
                  queryCount: _schematic.queries.length,
                  selectedPartId: _selectedPartId,
                  highlightedNodes: _highlightedNodes,
                  onPartTap: _handlePartSelected,
                  onNodeTap: _handleNodeSelected,
                  onManageQueries: _openQueryManager,
                  onOpenWhatIf: _canOpenWhatIf ? _openWhatIf : null,
                  whatIfDisabledReason: _whatIfDisabledReason,
                ),
                ExplanationPanel(
                  analysis: _analysis,
                  activeStepIndex: _activeStepIndex,
                  onStepSelected: _handleStepSelected,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectedPartBar extends StatelessWidget {
  const _SelectedPartBar({
    required this.part,
    required this.onEdit,
    required this.onDelete,
    required this.onDismiss,
    this.onSwap,
  });

  final SchematicPart part;
  final VoidCallback onEdit;
  final VoidCallback? onSwap;
  final VoidCallback onDelete;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final valueText = formatPartValue(part.type, part.value);
    final labelText = partTypeShortLabel(part.type);
    final isMissingControl =
        part.type.controlKind != ControlKind.none && part.control == null;
    final specText = valueText.isEmpty ? part.id : '${part.id} · $valueText';
    const warningColor = Color(0xFFB45309);
    final missingControlBadge = isMissingControl
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: warningColor.withValues(alpha: 0.45),
              ),
            ),
            child: const Text(
              'بدون کنترل',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: warningColor,
              ),
            ),
          )
        : null;

    final iconButtonStyle = IconButton.styleFrom(
      minimumSize: const Size(44, 44),
      tapTargetSize: MaterialTapTargetSize.padded,
    );

    final editButton = part.type != PartType.gnd
        ? FilledButton.tonalIcon(
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('ویرایش'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(44, 44),
              tapTargetSize: MaterialTapTargetSize.padded,
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
          )
        : null;

    final swapButton = onSwap != null
        ? IconButton(
            tooltip: 'جابه‌جایی پین‌ها (+ / −)',
            icon: const Icon(Icons.swap_horiz_rounded, size: 20),
            onPressed: onSwap,
            style: iconButtonStyle,
          )
        : null;

    final deleteButton = IconButton(
      tooltip: 'حذف المان',
      icon: Icon(
        Icons.delete_outline,
        size: 20,
        color: colorScheme.error,
      ),
      onPressed: onDelete,
      style: iconButtonStyle,
    );

    final closeButton = IconButton(
      tooltip: 'بستن',
      icon: const Icon(Icons.close, size: 20),
      onPressed: onDismiss,
      style: iconButtonStyle,
    );

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.4),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 520;
          if (!isCompact) {
            return Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 4),
              child: Row(
                children: [
                  Text(
                    labelText,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      specText,
                      style: engineeringTextStyle(
                        fontWeight: FontWeight.w700,
                        color: colorScheme.primary,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  if (missingControlBadge != null) ...[
                    const SizedBox(width: 8),
                    missingControlBadge,
                  ],
                  const Spacer(),
                  if (editButton != null) ...[
                    editButton,
                    const SizedBox(width: 4),
                  ],
                  ?swapButton,
                  deleteButton,
                  closeButton,
                ],
              ),
            );
          }

          return Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 2,
                        children: [
                          Text(
                            labelText,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              specText,
                              style: engineeringTextStyle(
                                fontWeight: FontWeight.w700,
                                color: colorScheme.primary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          ?missingControlBadge,
                        ],
                      ),
                    ),
                    closeButton,
                  ],
                ),
                const SizedBox(height: 2),
                Wrap(
                  alignment: WrapAlignment.start,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    ?editButton,
                    ?swapButton,
                    deleteButton,
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PresetInfoBar extends StatelessWidget {
  const _PresetInfoBar({
    required this.preset,
    required this.isCustom,
    this.savedCircuitName,
    this.hasUnsavedChanges = false,
  });

  final CircuitPreset preset;
  final bool isCustom;
  final String? savedCircuitName;
  final bool hasUnsavedChanges;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasSaved = savedCircuitName != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: hasSaved
                  ? colorScheme.secondaryContainer
                  : isCustom
                      ? colorScheme.tertiaryContainer
                      : colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              hasSaved
                  ? 'ذخیره‌شده'
                  : isCustom
                      ? 'مدار سفارشی'
                      : preset.category,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: hasSaved
                    ? colorScheme.onSecondaryContainer
                    : isCustom
                        ? colorScheme.onTertiaryContainer
                        : colorScheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: hasSaved
                ? Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        savedCircuitName!,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      if (hasUnsavedChanges)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: const Color(0xFFF59E0B)
                                  .withValues(alpha: 0.55),
                            ),
                          ),
                          child: const Text(
                            'تغییرات ذخیره‌نشده',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFB45309),
                            ),
                          ),
                        ),
                    ],
                  )
                : Text(
                    isCustom
                        ? 'هر تغییر بلافاصله به‌صورت زنده حل و بازتحلیل می‌شود. برای ذخیره از JSON استفاده کنید.'
                        : preset.description,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
        ],
      ),
    );
  }
}
