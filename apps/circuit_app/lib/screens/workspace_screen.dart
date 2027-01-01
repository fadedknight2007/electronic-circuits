import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sample_circuits.dart';
import '../state/circuit_analysis.dart';
import '../state/circuit_library_store.dart';
import '../state/schematic_editor.dart';
import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/multimeter.dart';
import '../utils/typography.dart';
import '../utils/wire_currents.dart';
import '../widgets/ac_frequency_dialog.dart';
import '../widgets/app_toast.dart';
import '../widgets/ask_panel.dart';
import '../widgets/circuit_library_sheet.dart';
import '../widgets/editor_toolbar.dart';
import '../widgets/error_banner.dart';
import '../widgets/explanation_panel.dart';
import '../widgets/json_io_dialog.dart';
import '../widgets/multimeter_card.dart';
import '../widgets/part_inspector_dialog.dart';
import '../widgets/query_manager_sheet.dart';
import '../widgets/results_panel.dart';
import '../widgets/results_sheet.dart';
import '../widgets/schematic_canvas.dart';
import '../widgets/selection_capsule.dart';
import '../widgets/view_toggles_capsule.dart';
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
  int _wideTabIndex = 0;

  // Multimeter state
  bool _multimeterActive = false;
  MultimeterMode _mmMode = MultimeterMode.voltage;
  ActiveProbeSlot _mmSlot = ActiveProbeSlot.red;
  PinRef? _mmRedPin;
  PinRef? _mmBlackPin;
  ProbeAnchor? _mmRedAnchor;
  ProbeAnchor? _mmBlackAnchor;
  Offset? _mmWireMarkerOffset;
  SchematicPart? _mmTappedPart;
  WireSegmentCurrent? _mmTappedWireCurrent;
  ComplexWireSegmentCurrent? _mmTappedAcWireCurrent;
  SeriesWireElement? _mmTappedSeriesElement;
  bool _mmIsWireTap = false;
  Set<String> _mmExcludedIds = const {};
  String? _mmStatusMessage;
  EditorTool _mmSavedTool = EditorTool.select;
  ResultsSheetSnap _mmSavedSheetSnap = ResultsSheetSnap.collapsed;
  bool _mmSavedSmartProbe = true;
  String? _mmSavedSelectedPartId;
  int? _mmSavedSelectedWireIndex;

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

  @override
  void dispose() {
    AppToast.dismiss();
    super.dispose();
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
      final topologyChanged =
          next.parts != _schematic.parts || next.wires != _schematic.wires;
      _schematic = next;
      _hasCustomEdits = true;
      _selectedWireIndex = null;
      if (topologyChanged) {
        _clearMultimeterProbes();
      }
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
      _clearMultimeterProbes();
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
      _clearMultimeterProbes();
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
      _clearMultimeterProbes();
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
      samples: sampleCircuits,
      onSampleSelected: (i) {
        _selectPreset(i);
      },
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
      _clearMultimeterProbes();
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
    AppToast.show(context, message, isError: isError);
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
    if (step != null && _sheetSnap == ResultsSheetSnap.full) {
      setState(() => _sheetSnap = ResultsSheetSnap.half);
    }
  }

  void _handleGroundPlaced(GridPoint point) {
    try {
      final res = _activeTool == EditorTool.opamp
          ? SchematicEditor.placeOpamp(_schematic, point)
          : SchematicEditor.addPart(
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
      final AcSource? ac;
      if (_activeTool == EditorTool.acVoltage) {
        ac = AcSource(amplitude: 10.0, phaseDeg: 0.0);
      } else if (_activeTool == EditorTool.acCurrent) {
        ac = AcSource(amplitude: 1.0, phaseDeg: 0.0);
      } else {
        ac = null;
      }
      final res = SchematicEditor.addPart(
        _schematic,
        type: type,
        pins: [start, end],
        ac: ac,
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
        var next = SchematicEditor.updatePart(_schematic, part);
        if (part.ac != null && next.acFrequency == null) {
          next = SchematicEditor.setAcFrequency(
            next,
            AcFrequency(value: 50.0, unit: AcFrequencyUnit.hz),
          );
        }
        _applySchematic(next);
      case DeletePartAction(:final partId):
        _deletePart(partId);
      case SwapPinsAction(:final partId):
        _applySchematic(SchematicEditor.swapPartPins(_schematic, partId));
      case RotateOpampAction(:final partId):
        _applySchematic(SchematicEditor.rotateOpamp(_schematic, partId));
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
              Flexible(child: SingleChildScrollView(child: banner)),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTokens.of(context).surfaceAlt,
                    foregroundColor: AppTokens.of(context).ink,
                    minimumSize: const Size(48, 48),
                    textStyle: const TextStyle(
                      fontFamily: kPersianFontFamily,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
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

  bool get _canOpenWhatIf {
    if (!_analysis.isValid) return false;
    if (_analysis.mode == AnalysisMode.ac) {
      return _analysis.acSolution != null &&
          _schematic.parts.any(
            (p) => p.type != PartType.gnd && p.type != PartType.opamp && (p.value != null || p.ac != null),
          );
    }
    return _analysis.solution != null &&
        _schematic.parts.any((p) => p.type != PartType.gnd && p.value != null);
  }

  String? get _whatIfDisabledReason {
    if (!_analysis.isValid) {
      return _analysis.errorTitle ?? 'مدار پایه قابل حل نیست.';
    }
    final hasEditable = _analysis.mode == AnalysisMode.ac
        ? _schematic.parts.any(
            (p) => p.type != PartType.gnd && p.type != PartType.opamp && (p.value != null || p.ac != null),
          )
        : _schematic.parts.any((p) => p.type != PartType.gnd && p.value != null);
    if (!hasEditable) {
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

  Future<void> _openFrequencyDialog() async {
    final hasAcSources = _schematic.parts.any((p) => p.ac != null);
    final res = await showAcFrequencyDialog(
      context,
      current: _schematic.acFrequency,
      hasAcSources: hasAcSources,
    );
    if (!mounted || res.cancelled) return;
    _applySchematic(SchematicEditor.setAcFrequency(_schematic, res.frequency));
  }

  Widget? _buildFrequencyChip() {
    final hasAcSources = _schematic.parts.any((p) => p.ac != null);
    final freq = _schematic.acFrequency;
    if (!hasAcSources && freq == null) {
      return null;
    }
    final tokens = AppTokens.of(context);
    final isMissing = hasAcSources && freq == null;
    final label = freq != null ? formatAcFrequency(freq) : 'تنظیم فرکانس AC';
    final fg = isMissing ? tokens.warning : tokens.emphasis;
    final bg = isMissing ? tokens.warningContainer : tokens.surface;
    final border = isMissing
        ? tokens.warning.withValues(alpha: 0.45)
        : tokens.outline;

    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: border, width: 1)),
      child: InkWell(
        key: const Key('ac_frequency_chip'),
        customBorder: const StadiumBorder(),
        onTap: _openFrequencyDialog,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.graphic_eq_rounded, size: 17, color: fg),
              const SizedBox(width: 6),
              Directionality(
                textDirection: isMissing
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: Text(
                  label,
                  style: engineeringTextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget? _buildSelectionCapsule() {
    final selectedPart = _findPart(_selectedPartId);
    if (selectedPart != null) {
      return SelectionCapsule.part(
        part: selectedPart,
        onEdit: () => _openPartInspector(selectedPart),
        onSwap:
            (selectedPart.type.pinCount == 2 ||
                selectedPart.type == PartType.opamp)
            ? () => _applySchematic(
                SchematicEditor.swapPartPins(_schematic, selectedPart.id),
              )
            : null,
        onRotate: selectedPart.type == PartType.opamp
            ? () => _applySchematic(
                SchematicEditor.rotateOpamp(_schematic, selectedPart.id),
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

  bool get _canOpenMultimeter =>
      _analysis.isValid &&
      (_analysis.solution != null || _analysis.acSolution != null);

  String? get _multimeterDisabledReason {
    if (!_analysis.isValid || _analysis.solution == null) {
      return _analysis.errorTitle ?? 'مدار قابل حل نیست.';
    }
    return null;
  }

  void _clearMultimeterProbes() {
    _mmRedPin = null;
    _mmBlackPin = null;
    _mmRedAnchor = null;
    _mmBlackAnchor = null;
    _mmWireMarkerOffset = null;
    _mmSlot = ActiveProbeSlot.red;
    _mmTappedPart = null;
    _mmTappedWireCurrent = null;
    _mmTappedAcWireCurrent = null;
    _mmTappedSeriesElement = null;
    _mmIsWireTap = false;
    _mmExcludedIds = const {};
    _mmStatusMessage = null;
  }

  void _handleDockToolSelected(EditorTool tool) {
    setState(() {
      if (_multimeterActive) {
        _multimeterActive = false;
        _showSmartProbe = _mmSavedSmartProbe;
      }
      _activeTool = tool;
    });
  }

  void _handleDockMeterTap() {
    if (!_canOpenMultimeter) {
      _showSnack(
        _multimeterDisabledReason ?? 'مدار قابل حل نیست.',
        isError: true,
      );
      return;
    }
    if (_multimeterActive) {
      _exitMultimeter();
    } else {
      _enterMultimeter();
    }
  }

  void _enterMultimeter() {
    if (!_canOpenMultimeter || _multimeterActive) return;
    setState(() {
      _mmSavedTool = _activeTool;
      _mmSavedSheetSnap = _sheetSnap;
      _mmSavedSmartProbe = _showSmartProbe;
      _mmSavedSelectedPartId = _selectedPartId;
      _mmSavedSelectedWireIndex = _selectedWireIndex;

      _multimeterActive = true;
      _activeTool = EditorTool.select;
      _showSmartProbe = false;
      _sheetSnap = ResultsSheetSnap.collapsed;
      _selectedPartId = null;
      _selectedWireIndex = null;
      _highlightedPartIds = const {};
      _highlightedNodes = const {};
      _highlightedFromStep = false;
      _mmStatusMessage = null;
    });
  }

  void _exitMultimeter() {
    if (!_multimeterActive) return;
    setState(() {
      _multimeterActive = false;
      _activeTool = _mmSavedTool;
      _sheetSnap = _mmSavedSheetSnap;
      _showSmartProbe = _mmSavedSmartProbe;
      _selectedPartId = _mmSavedSelectedPartId;
      _selectedWireIndex = _mmSavedSelectedWireIndex;
      _highlightedPartIds = _selectedPartId != null
          ? {_selectedPartId!}
          : const {};
      _mmStatusMessage = null;
    });
  }

  void _handleProbeAnchorTap(ProbeAnchor? anchor) {
    setState(() {
      _mmStatusMessage = null;
      if (anchor == null) {
        _mmStatusMessage = 'روی یک سیم یا پین المان بزنید.';
        return;
      }
      if (_mmRedAnchor == null) {
        _mmRedAnchor = anchor;
        _mmRedPin = anchor.pinRef;
        _mmSlot = ActiveProbeSlot.black;
      } else if (_mmBlackAnchor == null) {
        _mmBlackAnchor = anchor;
        _mmBlackPin = anchor.pinRef;
      } else if (_mmSlot == ActiveProbeSlot.red) {
        _mmRedAnchor = anchor;
        _mmRedPin = anchor.pinRef;
      } else {
        _mmBlackAnchor = anchor;
        _mmBlackPin = anchor.pinRef;
      }
    });
  }

  void _handleProbeAnchorDragged(ActiveProbeSlot slot, ProbeAnchor anchor) {
    setState(() {
      _mmStatusMessage = null;
      if (slot == ActiveProbeSlot.red) {
        _mmRedAnchor = anchor;
        _mmRedPin = anchor.pinRef;
        _mmSlot = ActiveProbeSlot.red;
      } else {
        _mmBlackAnchor = anchor;
        _mmBlackPin = anchor.pinRef;
        _mmSlot = ActiveProbeSlot.black;
      }
    });
  }

  void _handleMultimeterTap({
    required GridPoint? point,
    required SchematicPart? part,
    required GridPoint? wireSegA,
    required GridPoint? wireSegB,
    required double gx,
    required double gy,
  }) {
    final conv = _analysis.conversion;
    final sol = _analysis.solution;
    final acSol = _analysis.acSolution;
    if (conv == null || (sol == null && acSol == null)) return;

    setState(() {
      _mmStatusMessage = null;

      if (_mmMode == MultimeterMode.voltage ||
          _mmMode == MultimeterMode.thevenin) {
        PinRef? mapped;
        if (point != null) {
          mapped = mapPointToPinRef(_schematic, conv, point);
        } else if (part != null) {
          final targetPin = part.type == PartType.opamp
              ? part.pins[2]
              : part.pins[0];
          mapped = mapPointToPinRef(_schematic, conv, targetPin);
        } else if (wireSegA != null && wireSegB != null) {
          mapped = mapWireToPinRef(_schematic, conv, wireSegA, wireSegB);
        }
        if (mapped == null) {
          _mmStatusMessage = 'این نقطه به هیچ پین المانی متصل نیست.';
          return;
        }
        if (_mmRedPin == null) {
          _mmRedPin = mapped;
          _mmSlot = ActiveProbeSlot.black;
        } else if (_mmBlackPin == null) {
          _mmBlackPin = mapped;
        } else if (_mmSlot == ActiveProbeSlot.red) {
          _mmRedPin = mapped;
        } else {
          _mmBlackPin = mapped;
        }
        return;
      }

      if (_mmMode == MultimeterMode.current) {
        if (part != null && part.type != PartType.gnd) {
          _mmTappedPart = part;
          _mmIsWireTap = false;
          _mmWireMarkerOffset = null;
          _mmTappedWireCurrent = null;
          _mmTappedAcWireCurrent = null;
          _mmTappedSeriesElement = null;
          return;
        }
        if (wireSegA != null && wireSegB != null) {
          _mmTappedPart = null;
          _mmIsWireTap = true;
          _mmWireMarkerOffset = Offset(56.0 + gx * 56.0, 56.0 + gy * 56.0);
          if (acSol != null) {
            final cwc = computeComplexWireCurrents(
              schematic: _schematic,
              conversion: conv,
              solution: acSol,
            );
            _mmTappedWireCurrent = null;
            _mmTappedAcWireCurrent = cwc.currentAtPointOnSegment(
              wireSegA,
              wireSegB,
              gx,
              gy,
            );
            _mmTappedSeriesElement = cwc.seriesElementAtPointOnSegment(
              wireSegA,
              wireSegB,
              gx,
              gy,
            );
          } else if (sol != null) {
            final wc = WireCurrents.compute(
              schematic: _schematic,
              conversion: conv,
              solution: sol,
            );
            _mmTappedAcWireCurrent = null;
            _mmTappedWireCurrent = wc.currentAtPointOnSegment(
              wireSegA,
              wireSegB,
              gx,
              gy,
            );
            _mmTappedSeriesElement = wc.seriesElementAtPointOnSegment(
              wireSegA,
              wireSegB,
              gx,
              gy,
            );
          }
          return;
        }
        _mmStatusMessage = 'یک المان یا سیم را لمس کنید.';
        return;
      }

      if (_mmMode == MultimeterMode.power) {
        if (part != null && part.type != PartType.gnd) {
          _mmTappedPart = part;
          _mmIsWireTap = false;
          _mmTappedWireCurrent = null;
          _mmTappedAcWireCurrent = null;
          _mmTappedSeriesElement = null;
          return;
        }
        _mmStatusMessage = 'یک المان را لمس کنید.';
      }
    });
  }

  SchematicQuery? _buildMultimeterQuery({bool norton = false}) {
    switch (_mmMode) {
      case MultimeterMode.voltage:
        if (_mmRedPin == null) return null;
        final black = _mmBlackPin ?? findGroundPinRef(_schematic);
        if (black == null) return null;
        return SchematicVoltageQuery([_mmRedPin!, black]);
      case MultimeterMode.current:
        if (_mmTappedPart != null && _mmTappedPart!.type != PartType.gnd) {
          return SchematicCurrentQuery(_mmTappedPart!.id);
        }
        if (_mmIsWireTap &&
            (_mmTappedWireCurrent != null || _mmTappedAcWireCurrent != null) &&
            _mmTappedSeriesElement != null) {
          return SchematicCurrentQuery(_mmTappedSeriesElement!.elementId);
        }
        return null;
      case MultimeterMode.power:
        if (_mmTappedPart != null && _mmTappedPart!.type != PartType.gnd) {
          return SchematicPowerQuery(_mmTappedPart!.id);
        }
        return null;
      case MultimeterMode.thevenin:
        if (_mmRedPin == null || _mmBlackPin == null) return null;
        final exclude = _schematic.parts
            .where(
              (p) => p.type != PartType.gnd && _mmExcludedIds.contains(p.id),
            )
            .map((p) => p.id)
            .toList(growable: false);
        return norton
            ? SchematicNortonQuery([_mmRedPin!, _mmBlackPin!], exclude: exclude)
            : SchematicTheveninQuery([
                _mmRedPin!,
                _mmBlackPin!,
              ], exclude: exclude);
    }
  }

  void _saveMultimeterQuery({bool norton = false}) {
    final query = _buildMultimeterQuery(norton: norton);
    if (query == null) return;
    final error = validateQueryBeforeSave(
      schematic: _schematic,
      baseline: _analysis,
      query: query,
    );
    if (error != null) {
      setState(() => _mmStatusMessage = error);
      return;
    }
    _applySchematic(SchematicEditor.addQuery(_schematic, query));
    setState(() => _mmStatusMessage = null);
    _showSnack('پرسش ذخیره شد.');
  }

  Widget _buildMultimeterCard() {
    final conv = _analysis.conversion;
    final sol = _analysis.solution;
    final acSol = _analysis.acSolution;
    final isAc = _analysis.mode == AnalysisMode.ac && acSol != null;

    final vInfo = _mmMode == MultimeterMode.voltage && !isAc
        ? computeMultimeterVoltage(
            schematic: _schematic,
            conversion: conv,
            solution: sol,
            redPin: _mmRedPin,
            blackPin: _mmBlackPin,
          )
        : (voltage: null, effectiveBlack: null, error: null);

    final acVInfo = _mmMode == MultimeterMode.voltage && isAc
        ? computeMultimeterAcVoltage(
            schematic: _schematic,
            conversion: conv,
            acSolution: acSol,
            redPin: _mmRedPin,
            blackPin: _mmBlackPin,
          )
        : (voltage: null, effectiveBlack: null, error: null);

    final excludeList = _schematic.parts
        .where(
          (p) => p.type != PartType.gnd && _mmExcludedIds.contains(p.id),
        )
        .map((p) => p.id)
        .toList(growable: false);

    final thPreview =
        _mmMode == MultimeterMode.thevenin &&
            !isAc &&
            _mmRedPin != null &&
            _mmBlackPin != null
        ? solveTheveninPreview(
            schematic: _schematic,
            plus: _mmRedPin!,
            minus: _mmBlackPin!,
            exclude: excludeList,
          )
        : (result: null, errorTitle: null, errorMessage: null);

    final acThPreview =
        _mmMode == MultimeterMode.thevenin &&
            isAc &&
            _mmRedPin != null &&
            _mmBlackPin != null
        ? solveTheveninAcPreview(
            schematic: _schematic,
            plus: _mmRedPin!,
            minus: _mmBlackPin!,
            exclude: excludeList,
          )
        : (result: null, errorTitle: null, errorMessage: null);

    final elementOptions = [
      for (final p in _schematic.parts)
        if (p.type != PartType.gnd) p.id,
    ];

    final canSave = _mmMode == MultimeterMode.thevenin
        ? (_mmRedPin != null &&
              _mmBlackPin != null &&
              (isAc ? acThPreview.result != null : thPreview.result != null))
        : _buildMultimeterQuery() != null;

    return MultimeterCard(
      mode: _mmMode,
      isAcMode: isAc,
      onModeChanged: (mode) => setState(() {
        _mmMode = mode;
        _mmStatusMessage = null;
      }),
      activeProbeSlot: _mmSlot,
      onActiveProbeSlotChanged: (slot) => setState(() => _mmSlot = slot),
      redPin: _mmRedPin,
      blackPin: _mmBlackPin,
      effectiveBlackPin: isAc ? acVInfo.effectiveBlack : vInfo.effectiveBlack,
      voltageReading: vInfo.voltage,
      acVoltageReading: acVInfo.voltage,
      tappedPart: _mmTappedPart,
      tappedPartCurrent: _mmTappedPart != null
          ? sol?.elementCurrents[_mmTappedPart!.id]
          : null,
      tappedPartPower: _mmTappedPart != null
          ? sol?.elementPowers[_mmTappedPart!.id]
          : null,
      acPartCurrent: _mmTappedPart != null
          ? acSol?.elementCurrents[_mmTappedPart!.id]
          : null,
      acPartPower: _mmTappedPart != null
          ? acSol?.elementPowers[_mmTappedPart!.id]
          : null,
      tappedWireCurrent: _mmTappedWireCurrent,
      acWireCurrent: _mmTappedAcWireCurrent,
      tappedSeriesElement: _mmTappedSeriesElement,
      isWireTap: _mmIsWireTap,
      theveninResult: thPreview.result,
      acTheveninResult: acThPreview.result,
      theveninError: isAc
          ? (acThPreview.errorMessage ?? acThPreview.errorTitle)
          : (thPreview.errorMessage ?? thPreview.errorTitle),
      elementOptions: elementOptions,
      excludedIds: _mmExcludedIds,
      onToggleExclude: (id) => setState(() {
        final next = Set<String>.from(_mmExcludedIds);
        if (!next.add(id)) next.remove(id);
        _mmExcludedIds = next;
      }),
      statusMessage: _mmStatusMessage ?? (isAc ? acVInfo.error : vInfo.error),
      canSavePrimary: canSave,
      onClearProbes: () => setState(_clearMultimeterProbes),
      onSavePrimary: () => _saveMultimeterQuery(norton: false),
      onSaveNorton: () => _saveMultimeterQuery(norton: true),
      onClose: _exitMultimeter,
    );
  }

  Widget _buildCanvas({required EdgeInsets obscuredInsets}) {
    final redPt = _mmRedPin != null
        ? pointForPinRef(_schematic, _mmRedPin!)
        : null;
    final blackPt = _mmBlackPin != null
        ? pointForPinRef(_schematic, _mmBlackPin!)
        : null;

    return SchematicCanvas(
      schematic: _schematic,
      conversion: _analysis.conversion,
      nodeOfPoint: _analysis.conversion?.nodeOfPoint,
      solution: _analysis.solution,
      acSolution: _analysis.acSolution,
      showWireCurrents:
          _analysis.mode == AnalysisMode.ac && _showReferenceArrows,
      selectedPartId: _multimeterActive ? null : _selectedPartId,
      highlightedPartIds: _multimeterActive ? const {} : _highlightedPartIds,
      highlightedNodes: _multimeterActive ? const {} : _highlightedNodes,
      highlightedFromStep: _multimeterActive ? false : _highlightedFromStep,
      errorIds: _analysis.involvedIds.toSet(),
      activeTool: _multimeterActive ? EditorTool.select : _activeTool,
      editMode: !_multimeterActive && _activeTool != EditorTool.select,
      showNodeBadges: _showNodeBadges,
      showReferenceArrows: _showReferenceArrows,
      enableProbe: !_multimeterActive && _showSmartProbe,
      fitKey: _canvasFitVersion,
      obscuredInsets: obscuredInsets,
      onPartSelected: _handlePartSelected,
      onNodeSelected: _handleNodeSelected,
      onWireSelected: _handleWireSelected,
      onGridTap: _handleGroundPlaced,
      onWireCompleted: _handleWireCompleted,
      onDeleteAt: _handleDeleteAt,
      onTwoPinPartPlaced: _handleTwoPinPartPlaced,
      multimeterActive: _multimeterActive,
      isVoltageOrTheveninMeterMode:
          _mmMode == MultimeterMode.voltage ||
          _mmMode == MultimeterMode.thevenin,
      redProbePoint: redPt,
      blackProbePoint: blackPt,
      redProbeAnchor: _mmRedAnchor,
      blackProbeAnchor: _mmBlackAnchor,
      meterWireMarkerOffset: _mmMode == MultimeterMode.current
          ? _mmWireMarkerOffset
          : null,
      onMultimeterTap: _handleMultimeterTap,
      onProbeAnchorTap: _handleProbeAnchorTap,
      onProbeAnchorDragged: _handleProbeAnchorDragged,
      onOpenMultimeter: _canOpenMultimeter
          ? (_multimeterActive ? _exitMultimeter : _enterMultimeter)
          : null,
      multimeterDisabledReason: _multimeterDisabledReason,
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
              child: Row(
                children: [
                  for (final (idx, label) in const [
                    (0, 'نتایج'),
                    (1, 'گام‌به‌گام'),
                    (2, 'پرسش و What-If'),
                  ])
                    Expanded(
                      child: Material(
                        color: _wideTabIndex == idx
                            ? tokens.emphasis
                            : Colors.transparent,
                        shape: const StadiumBorder(),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () => setState(() => _wideTabIndex = idx),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 48),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: _wideTabIndex == idx
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: _wideTabIndex == idx
                                      ? tokens.onEmphasis
                                      : tokens.inkMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _wideTabIndex,
              children: [
                ResultsPanel(
                  analysis: _analysis,
                  schematic: _schematic,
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
                AskPanel(
                  analysis: _analysis,
                  queryCount: _schematic.queries.length,
                  onManageQueries: _openQueryManager,
                  onOpenWhatIf: _canOpenWhatIf ? _openWhatIf : null,
                  whatIfDisabledReason: _whatIfDisabledReason,
                  onOpenMultimeter: _canOpenMultimeter
                      ? _enterMultimeter
                      : null,
                  multimeterDisabledReason: _multimeterDisabledReason,
                ),
              ],
            ),
          ),
        ],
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
            obscuredInsets: EdgeInsets.only(
              right: _wideDockSpace,
              bottom: _multimeterActive ? 190 : 0,
            ),
          ),
        ),
        Positioned(
          top: AppSpacing.sm,
          left: 64,
          right: 64,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ViewTogglesCapsule(
                    showNodeBadges: _showNodeBadges,
                    showReferenceArrows: _showReferenceArrows,
                    showSmartProbe: _showSmartProbe,
                    onToggleNodeBadges: () =>
                        setState(() => _showNodeBadges = !_showNodeBadges),
                    onToggleReferenceArrows: () => setState(
                      () => _showReferenceArrows = !_showReferenceArrows,
                    ),
                    onToggleSmartProbe: () =>
                        setState(() => _showSmartProbe = !_showSmartProbe),
                  ),
                  ?_buildFrequencyChip(),
                ],
              ),
              if (!_analysis.isValid) ...[
                const SizedBox(height: AppSpacing.sm),
                Center(
                  child: _ErrorOverlayPill(
                    title: _analysis.errorTitle ?? 'خطا در تحلیل مدار',
                    onTap: () => _showErrorDetails(isWide: true),
                  ),
                ),
              ],
            ],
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
              multimeterActive: _multimeterActive,
              multimeterEnabled: _canOpenMultimeter,
              onMultimeterTap: _handleDockMeterTap,
              onToolSelected: _handleDockToolSelected,
            ),
          ),
        ),
        if (_multimeterActive)
          Positioned(
            left: AppSpacing.md,
            right: _wideDockSpace,
            bottom: AppSpacing.md,
            child: Center(child: _buildMultimeterCard()),
          )
        else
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

    final obscuredBottom = _multimeterActive
        ? collapsedHeight + 190
        : (_sheetHighlightObscuredBottom ??
              (collapsedHeight + _narrowDockSpace));

    return Stack(
      children: [
        Positioned.fill(
          child: _buildCanvas(
            obscuredInsets: EdgeInsets.only(bottom: obscuredBottom),
          ),
        ),
        Positioned(
          top: AppSpacing.sm,
          left: AppSpacing.sm,
          right: 64,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ViewTogglesCapsule(
                    showNodeBadges: _showNodeBadges,
                    showReferenceArrows: _showReferenceArrows,
                    showSmartProbe: _showSmartProbe,
                    onToggleNodeBadges: () =>
                        setState(() => _showNodeBadges = !_showNodeBadges),
                    onToggleReferenceArrows: () => setState(
                      () => _showReferenceArrows = !_showReferenceArrows,
                    ),
                    onToggleSmartProbe: () =>
                        setState(() => _showSmartProbe = !_showSmartProbe),
                  ),
                  ?_buildFrequencyChip(),
                ],
              ),
              if (!_analysis.isValid) ...[
                const SizedBox(height: AppSpacing.sm),
                Center(
                  child: _ErrorOverlayPill(
                    title: _analysis.errorTitle ?? 'خطا در تحلیل مدار',
                    onTap: () => _showErrorDetails(isWide: false),
                  ),
                ),
              ],
            ],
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
                  if (_multimeterActive) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                      child: _buildMultimeterCard(),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                  ] else ...[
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
                  ],
                  Center(
                    child: EditorToolbar(
                      activeTool: _activeTool,
                      direction: Axis.horizontal,
                      useDialogForPalette: false,
                      multimeterActive: _multimeterActive,
                      multimeterEnabled: _canOpenMultimeter,
                      onMultimeterTap: _handleDockMeterTap,
                      onToolSelected: _handleDockToolSelected,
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
              schematic: _schematic,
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
            askChild: AskPanel(
              analysis: _analysis,
              queryCount: _schematic.queries.length,
              onManageQueries: _openQueryManager,
              onOpenWhatIf: _canOpenWhatIf ? _openWhatIf : null,
              whatIfDisabledReason: _whatIfDisabledReason,
              onOpenMultimeter: _canOpenMultimeter ? _enterMultimeter : null,
              multimeterDisabledReason: _multimeterDisabledReason,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final preset = sampleCircuits[_selectedPresetIndex];

    return PopScope(
      canPop: !_multimeterActive,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _multimeterActive) {
          _exitMultimeter();
        }
      },
      child: Scaffold(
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
