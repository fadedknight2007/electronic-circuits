import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sample_circuits.dart';
import '../state/circuit_analysis.dart';
import '../state/circuit_library_store.dart';
import '../state/schematic_editor.dart';
import '../theme/app_tokens.dart';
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
import '../widgets/results_sheet.dart';
import '../widgets/schematic_canvas.dart';
import '../widgets/selection_capsule.dart';
import '../widgets/what_if_sheet.dart';
import '../widgets/workspace_drawer.dart';
import '../widgets/workspace_top_bar.dart';
import 'vision_line_scan_screen.dart';
import 'vision_review_screen.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({
    super.key,
    this.libraryStore,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
  });

  final CircuitLibraryStore? libraryStore;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  static const double _narrowDockSpace = 80.0;
  static const double _wideDockSpace = 80.0;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  late final CircuitLibraryStore _libraryStore;
  late int _selectedPresetIndex;
  late Schematic _schematic;
  late Schematic _savedSnapshot;
  late CircuitAnalysisResult _analysis;
  final List<Schematic> _undoStack = [];
  final List<Schematic> _redoStack = [];

  String? _activeCircuitId;
  String? _activeCircuitName;

  EditorTool _activeTool = EditorTool.select;
  bool _hasCustomEdits = false;
  bool _showNodeBadges = true;
  bool _showReferenceArrows = true;
  bool _showSmartProbe = true;

  String? _selectedPartId;
  int? _selectedWireIndex;
  int? _activeStepIndex;
  int _canvasFitVersion = 0;
  Set<String> _highlightedPartIds = const {};
  Set<String> _highlightedNodes = const {};
  bool _highlightedFromStep = false;

  ResultsSheetSnap _sheetSnap = ResultsSheetSnap.collapsed;
  double? _sheetHighlightObscuredBottom;
  bool _showWideResultsPanel = true;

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

  void _pushUndoSnapshot(Schematic snapshot) {
    _undoStack.add(snapshot);
    if (_undoStack.length > 40) {
      _undoStack.removeAt(0);
    }
  }

  void _applySchematic(
    Schematic next, {
    bool recordUndo = true,
    bool refitCanvas = false,
  }) {
    setState(() {
      if (recordUndo) {
        _pushUndoSnapshot(_schematic);
        _redoStack.clear();
      }
      _schematic = next;
      _hasCustomEdits = true;
      _selectedWireIndex = null;
      if (refitCanvas) {
        _sheetHighlightObscuredBottom = null;
        _canvasFitVersion++;
      }
      _analysis = CircuitAnalysisResult.analyze(_schematic);
      _activeStepIndex = null;
      _highlightedFromStep = false;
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
      _redoStack.add(_schematic);
      _schematic = previous;
      _analysis = CircuitAnalysisResult.analyze(_schematic);
      _clearHighlights();
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final next = _redoStack.removeLast();
    setState(() {
      _pushUndoSnapshot(_schematic);
      _schematic = next;
      _analysis = CircuitAnalysisResult.analyze(_schematic);
      _clearHighlights();
    });
  }

  Future<void> _selectPreset(int index) async {
    if (_hasUnsavedChanges) {
      final decision = await showUnsavedChangesDialog(
        context,
        activeCircuitName: _activeCircuitName,
      );
      if (!mounted || decision == UnsavedChangesDecision.cancel) return;
      if (decision == UnsavedChangesDecision.saveAndOpen) {
        final savedOk = await _quickSave();
        if (!mounted || !savedOk) return;
      }
    }

    final preset = sampleCircuits[index];
    setState(() {
      _undoStack.clear();
      _redoStack.clear();
      _selectedPresetIndex = index;
      _hasCustomEdits = false;
      _activeCircuitId = null;
      _activeCircuitName = null;
      _schematic = preset.schematic;
      _savedSnapshot = preset.schematic;
      _sheetHighlightObscuredBottom = null;
      _canvasFitVersion++;
      _analysis = CircuitAnalysisResult.analyze(_schematic);
      _clearHighlights();
    });
  }

  Future<bool> _quickSave() async {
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
        if (!mounted || name == null) return false;
        saved = await _libraryStore.save(name: name, schematic: _schematic);
      }
      if (!mounted) return false;
      setState(() {
        _activeCircuitId = saved.id;
        _activeCircuitName = saved.name;
        _savedSnapshot = _schematic;
      });
      _showSnack('مدار «${saved.name}» ذخیره شد.');
      return true;
    } catch (e) {
      _showSnack('ذخیره مدار انجام نشد: $e', isError: true);
      return false;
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
      _redoStack.clear();
      _schematic = loaded.schematic;
      _savedSnapshot = loaded.schematic;
      _activeCircuitId = loaded.entry.id;
      _activeCircuitName = loaded.entry.name;
      _hasCustomEdits = true;
      _sheetHighlightObscuredBottom = null;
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
    _selectedWireIndex = null;
    _activeStepIndex = null;
    _highlightedPartIds = const {};
    _highlightedNodes = const {};
    _highlightedFromStep = false;
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    final width = MediaQuery.sizeOf(context).width;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final isNarrow = width < 900;
    final bottomMargin = isNarrow
        ? ResultsSheet.headerHeight +
              bottomSafe +
              _narrowDockSpace +
              AppSpacing.sm
        : AppSpacing.lg;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            bottomMargin,
          ),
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

  String? _nodeForWire(int? wireIndex) {
    if (wireIndex == null ||
        wireIndex < 0 ||
        wireIndex >= _schematic.wires.length) {
      return null;
    }
    final map = _analysis.conversion?.nodeOfPoint;
    if (map == null) return null;
    final wire = _schematic.wires[wireIndex];
    if (wire.isEmpty) return null;
    return map[wire.first];
  }

  void _handlePartSelected(String? partId) {
    setState(() {
      _selectedPartId = partId;
      _selectedWireIndex = null;
      _activeStepIndex = null;
      _highlightedPartIds = partId != null ? {partId} : const {};
      _highlightedNodes = const {};
      _highlightedFromStep = false;
    });
  }

  void _handleNodeSelected(String? node) {
    setState(() {
      _selectedPartId = null;
      _selectedWireIndex = null;
      _activeStepIndex = null;
      _highlightedPartIds = const {};
      _highlightedNodes = node != null ? {node} : const {};
      _highlightedFromStep = false;
    });
  }

  void _handleWireSelected(int wireIndex) {
    setState(() {
      _selectedPartId = null;
      _selectedWireIndex = wireIndex;
      _activeStepIndex = null;
      _highlightedPartIds = const {};
      _highlightedFromStep = false;
    });
  }

  void _dismissSelection() {
    setState(() {
      _selectedPartId = null;
      _selectedWireIndex = null;
      _highlightedPartIds = const {};
      _highlightedNodes = const {};
      _highlightedFromStep = false;
    });
  }

  void _handleStepSelected(int? index, ExplainStep? step) {
    setState(() {
      _activeStepIndex = index;
      _selectedPartId = null;
      _selectedWireIndex = null;
      if (step == null) {
        _highlightedPartIds = const {};
        _highlightedNodes = const {};
        _highlightedFromStep = false;
      } else {
        _highlightedPartIds = step.elements.toSet();
        _highlightedNodes = step.nodes.toSet();
        _highlightedFromStep = true;
      }
    });
  }

  void _focusCanvasAboveHalfSheet(double halfHeight) {
    setState(() {
      if (_sheetSnap == ResultsSheetSnap.full) {
        _sheetSnap = ResultsSheetSnap.half;
      }
      _sheetHighlightObscuredBottom = halfHeight;
      _canvasFitVersion++;
    });
  }

  void _handlePartSelectedFromSheet(String partId, double halfHeight) {
    _handlePartSelected(partId);
    _focusCanvasAboveHalfSheet(halfHeight);
  }

  void _handleNodeSelectedFromSheet(String node, double halfHeight) {
    _handleNodeSelected(node);
    _focusCanvasAboveHalfSheet(halfHeight);
  }

  void _handleStepSelectedFromSheet(
    int? index,
    ExplainStep? step,
    double halfHeight,
  ) {
    _handleStepSelected(index, step);
    if (step != null) {
      _focusCanvasAboveHalfSheet(halfHeight);
    }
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
      final cut = SchematicEditor.cutWiresUnderPart(res.schematic, res.part.id);
      _applySchematic(cut.schematic);
      _handlePartSelected(res.part.id);
      if (cut.blockedByJunction) {
        _showSnack('زیر این قطعه انشعاب هست؛ سیم خودکار بریده نشد.');
      }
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

  void _deleteSelectedWire() {
    final idx = _selectedWireIndex;
    if (idx == null) return;
    _applySchematic(SchematicEditor.removeWireAt(_schematic, idx));
    _showSnack('سیم حذف شد.');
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
              Text(
                'تایید حذف المان وابسته‌دار',
                style: TextStyle(fontSize: 16),
              ),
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
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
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
                            label: Text(
                              id,
                              style: const TextStyle(fontSize: 12),
                            ),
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
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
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
      MaterialPageRoute(builder: (context) => const VisionReviewScreen()),
    );
    if (!mounted || imported == null) return;
    _applySchematic(imported, recordUndo: true, refitCanvas: true);
    _showSnack('پیش‌نویس تشخیص تصویر به مدار اعمال شد.');
  }

  Future<void> _openVisionLineScan() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (context) => const VisionLineScanScreen()),
    );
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

  Future<void> _showErrorDetails({required bool isWide}) {
    final showSecondaryMissingControl =
        _analysis.missingValueIds.isNotEmpty &&
        _analysis.missingControlIds.isNotEmpty;
    final banner = ErrorBanner(
      title: _analysis.errorTitle ?? 'خطا در تحلیل مدار',
      message: _analysis.errorMessage ?? '',
      involvedIds: _analysis.involvedIds,
      secondaryLabel: showSecondaryMissingControl
          ? 'منابع وابسته بدون مرجع کنترل:'
          : null,
      secondaryIds: showSecondaryMissingControl
          ? _analysis.missingControlIds
          : const [],
    );

    if (isWide) {
      return showDialog<void>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            contentPadding: const EdgeInsets.all(AppSpacing.lg),
            content: SizedBox(width: 420, child: banner),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('بستن'),
              ),
            ],
          ),
        ),
      );
    }

    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              banner,
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTokens.of(context).surfaceAlt,
                    foregroundColor: AppTokens.of(context).ink,
                    textStyle: const TextStyle(
                      fontFamily: kPersianFontFamily,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: const Text('بستن'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool get _canOpenWhatIf =>
      _analysis.isValid &&
      _schematic.parts.any((p) => p.type != PartType.gnd && p.value != null);

  String? get _whatIfDisabledReason {
    if (!_analysis.isValid) {
      return _analysis.errorTitle ?? 'مدار پایه قابل حل نیست.';
    }
    if (!_schematic.parts.any(
      (p) => p.type != PartType.gnd && p.value != null,
    )) {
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
      onAdd: (query) =>
          _applySchematic(SchematicEditor.addQuery(_schematic, query)),
      onUpdate: (index, query) => _applySchematic(
        SchematicEditor.updateQueryAt(_schematic, index, query),
      ),
      onDelete: (index) =>
          _applySchematic(SchematicEditor.removeQueryAt(_schematic, index)),
    );
  }

  Widget? _buildSelectionCapsule() {
    final selectedPart = _findPart(_selectedPartId);
    if (selectedPart != null) {
      return SelectionCapsule.part(
        part: selectedPart,
        onEdit: () => _openPartInspector(selectedPart),
        onSwap: selectedPart.type.pinCount == 2
            ? () => _applySchematic(
                SchematicEditor.swapPartPins(_schematic, selectedPart.id),
              )
            : null,
        onDelete: () => _deletePart(selectedPart.id),
        onDismiss: _dismissSelection,
      );
    }
    if (_selectedWireIndex != null) {
      return SelectionCapsule.wire(
        wireIndex: _selectedWireIndex!,
        nodeName: _nodeForWire(_selectedWireIndex),
        groundNode: _analysis.netlist?.ground ?? '0',
        onDelete: _deleteSelectedWire,
        onDismiss: _dismissSelection,
      );
    }
    return null;
  }

  Widget _buildCanvas({required EdgeInsets obscuredInsets}) {
    return SchematicCanvas(
      schematic: _schematic,
      conversion: _analysis.conversion,
      nodeOfPoint: _analysis.conversion?.nodeOfPoint,
      solution: _analysis.solution,
      selectedPartId: _selectedPartId,
      highlightedPartIds: _highlightedPartIds,
      highlightedNodes: _highlightedNodes,
      highlightedFromStep: _highlightedFromStep,
      errorIds: _analysis.involvedIds.toSet(),
      activeTool: _activeTool,
      editMode: _activeTool != EditorTool.select,
      showNodeBadges: _showNodeBadges,
      showReferenceArrows: _showReferenceArrows,
      enableProbe: _showSmartProbe,
      fitKey: _canvasFitVersion,
      obscuredInsets: obscuredInsets,
      onPartSelected: _handlePartSelected,
      onNodeSelected: _handleNodeSelected,
      onWireSelected: _handleWireSelected,
      onGridTap: _handleGroundPlaced,
      onWireCompleted: _handleWireCompleted,
      onDeleteAt: _handleDeleteAt,
      onTwoPinPartPlaced: _handleTwoPinPartPlaced,
    );
  }

  Widget _buildWideInspectorPanel() {
    final tokens = AppTokens.of(context);
    return Container(
      width: 400,
      decoration: BoxDecoration(
        color: tokens.surface,
        border: BorderDirectional(
          start: BorderSide(color: tokens.outline, width: 1),
        ),
      ),
      child: DefaultTabController(
        length: 2,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: tokens.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadius.capsule),
                ),
                child: const TabBar(
                  tabs: [
                    Tab(
                      height: 44,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.table_chart_outlined, size: 17),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'نتایج عددی',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Tab(
                      height: 44,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.school_outlined, size: 17),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'حل تشریحی',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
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
      ),
    );
  }

  Widget _buildWideLayout() {
    final tokens = AppTokens.of(context);
    final selectionCapsule = _buildSelectionCapsule();

    final canvasStack = Stack(
      children: [
        Positioned.fill(
          child: _buildCanvas(
            obscuredInsets: const EdgeInsets.only(right: _wideDockSpace),
          ),
        ),
        if (!_analysis.isValid)
          Positioned(
            top: AppSpacing.md,
            left: 64,
            right: 64,
            child: Center(
              child: _ErrorOverlayPill(
                title: _analysis.errorTitle ?? 'خطا در تحلیل مدار',
                onTap: () => _showErrorDetails(isWide: true),
              ),
            ),
          ),
        Positioned(
          top: AppSpacing.sm,
          left: AppSpacing.sm,
          child: Material(
            color: tokens.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
              side: BorderSide(color: tokens.outline, width: 1),
            ),
            elevation: 1,
            child: IconButton(
              tooltip: 'نمایش/پنهان کردن نتایج',
              style: IconButton.styleFrom(
                minimumSize: const Size(48, 48),
                fixedSize: const Size(48, 48),
              ),
              icon: Icon(
                _showWideResultsPanel
                    ? Icons.chevron_left_rounded
                    : Icons.chevron_right_rounded,
                size: 22,
                color: tokens.ink,
              ),
              onPressed: () => setState(
                () => _showWideResultsPanel = !_showWideResultsPanel,
              ),
            ),
          ),
        ),
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          child: Center(
            child: EditorToolbar(
              activeTool: _activeTool,
              direction: Axis.vertical,
              useDialogForPalette: true,
              onToolSelected: (tool) => setState(() => _activeTool = tool),
            ),
          ),
        ),
        Positioned(
          left: AppSpacing.sm,
          right: _wideDockSpace,
          bottom: AppSpacing.md,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_activeTool != EditorTool.select) ...[
                EditorHintPill(activeTool: _activeTool),
                if (selectionCapsule != null)
                  const SizedBox(height: AppSpacing.sm),
              ],
              ?selectionCapsule,
            ],
          ),
        ),
      ],
    );

    return Row(
      children: [
        Expanded(child: canvasStack),
        if (_showWideResultsPanel) _buildWideInspectorPanel(),
      ],
    );
  }

  Widget _buildNarrowLayout(BoxConstraints constraints) {
    final bodyHeight = constraints.maxHeight;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final collapsedHeight = ResultsSheet.heightForSnap(
      ResultsSheetSnap.collapsed,
      bodyHeight: bodyHeight,
      bottomSafeArea: bottomSafe,
    );
    final halfHeight = ResultsSheet.heightForSnap(
      ResultsSheetSnap.half,
      bodyHeight: bodyHeight,
      bottomSafeArea: bottomSafe,
    );
    final selectionCapsule = _buildSelectionCapsule();
    final isSheetCollapsed = _sheetSnap == ResultsSheetSnap.collapsed;

    final obscuredBottom =
        _sheetHighlightObscuredBottom ?? (collapsedHeight + _narrowDockSpace);

    return Stack(
      children: [
        Positioned.fill(
          child: _buildCanvas(
            obscuredInsets: EdgeInsets.only(bottom: obscuredBottom),
          ),
        ),
        if (!_analysis.isValid)
          Positioned(
            top: AppSpacing.sm,
            left: 64,
            right: 64,
            child: Center(
              child: _ErrorOverlayPill(
                title: _analysis.errorTitle ?? 'خطا در تحلیل مدار',
                onTap: () => _showErrorDetails(isWide: false),
              ),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: collapsedHeight,
          child: IgnorePointer(
            ignoring: !isSheetCollapsed,
            child: ExcludeSemantics(
              excluding: !isSheetCollapsed,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_activeTool != EditorTool.select) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                      child: EditorHintPill(activeTool: _activeTool),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                  ],
                  if (selectionCapsule != null) ...[
                    selectionCapsule,
                    const SizedBox(height: AppSpacing.xs),
                  ],
                  Center(
                    child: EditorToolbar(
                      activeTool: _activeTool,
                      direction: Axis.horizontal,
                      useDialogForPalette: false,
                      onToolSelected: (tool) =>
                          setState(() => _activeTool = tool),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ResultsSheet(
            bodyHeight: bodyHeight,
            bottomSafeArea: bottomSafe,
            snap: _sheetSnap,
            onSnapChanged: (next) => setState(() {
              _sheetSnap = next;
              if (next == ResultsSheetSnap.collapsed) {
                _sheetHighlightObscuredBottom = null;
              }
            }),
            resultsChild: ResultsPanel(
              analysis: _analysis,
              queryCount: _schematic.queries.length,
              selectedPartId: _selectedPartId,
              highlightedNodes: _highlightedNodes,
              onPartTap: (partId) =>
                  _handlePartSelectedFromSheet(partId, halfHeight),
              onNodeTap: (node) =>
                  _handleNodeSelectedFromSheet(node, halfHeight),
              onManageQueries: _openQueryManager,
              onOpenWhatIf: _canOpenWhatIf ? _openWhatIf : null,
              whatIfDisabledReason: _whatIfDisabledReason,
            ),
            explanationChild: ExplanationPanel(
              analysis: _analysis,
              activeStepIndex: _activeStepIndex,
              onStepSelected: (index, step) =>
                  _handleStepSelectedFromSheet(index, step, halfHeight),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final preset = sampleCircuits[_selectedPresetIndex];

    return Scaffold(
      key: _scaffoldKey,
      resizeToAvoidBottomInset: false,
      appBar: WorkspaceTopBar(
        presetTitle: preset.title,
        presetCategory: preset.category,
        isCustomEdited: _hasCustomEdits,
        savedCircuitName: _activeCircuitName,
        hasSavedCircuit: _activeCircuitId != null,
        hasUnsavedChanges: _hasUnsavedChanges,
        canUndo: _undoStack.isNotEmpty,
        canRedo: _redoStack.isNotEmpty,
        onOpenMenu: () => _scaffoldKey.currentState?.openDrawer(),
        onUndo: _undo,
        onRedo: _redo,
        onSave: () {
          _quickSave();
        },
      ),
      drawer: WorkspaceDrawer(
        selectedPresetIndex: _selectedPresetIndex,
        hasCustomEdits: _hasCustomEdits,
        showReferenceArrows: _showReferenceArrows,
        showNodeBadges: _showNodeBadges,
        showSmartProbe: _showSmartProbe,
        themeMode: widget.themeMode,
        onSelectPreset: (index) {
          _selectPreset(index);
        },
        onOpenLibrary: () {
          _openLibrary();
        },
        onOpenVisionScan: () {
          _openVisionChooser();
        },
        onOpenQueryManager: () {
          _openQueryManager();
        },
        onOpenJsonIo: () {
          _openJsonIo();
        },
        onToggleReferenceArrows: () =>
            setState(() => _showReferenceArrows = !_showReferenceArrows),
        onToggleNodeBadges: () =>
            setState(() => _showNodeBadges = !_showNodeBadges),
        onToggleSmartProbe: () =>
            setState(() => _showSmartProbe = !_showSmartProbe),
        onThemeModeChanged: widget.onThemeModeChanged,
        onClearCircuit: _clearCircuit,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 900) {
            return _buildWideLayout();
          }
          return _buildNarrowLayout(constraints);
        },
      ),
    );
  }
}

class _ErrorOverlayPill extends StatelessWidget {
  const _ErrorOverlayPill({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);

    return Material(
      color: colorScheme.errorContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.capsule),
        side: BorderSide(
          color: colorScheme.error.withValues(alpha: 0.55),
          width: 1,
        ),
      ),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.capsule),
            boxShadow: tokens.capsuleShadow,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 18,
                color: colorScheme.error,
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
