import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sample_circuits.dart';
import '../state/circuit_analysis.dart';
import '../state/schematic_editor.dart';
import '../utils/equation_formatter.dart';
import '../widgets/editor_toolbar.dart';
import '../widgets/error_banner.dart';
import '../widgets/explanation_panel.dart';
import '../widgets/json_io_dialog.dart';
import '../widgets/part_inspector_dialog.dart';
import '../widgets/results_panel.dart';
import '../widgets/schematic_canvas.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({super.key});

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  late int _selectedPresetIndex;
  late Schematic _schematic;
  late CircuitAnalysisResult _analysis;
  final List<Schematic> _undoStack = [];

  bool _editMode = false;
  EditorTool _activeTool = EditorTool.select;
  bool _hasCustomEdits = false;
  bool _showNodeBadges = true;

  String? _selectedPartId;
  int? _activeStepIndex;
  Set<String> _highlightedPartIds = const {};
  Set<String> _highlightedNodes = const {};

  @override
  void initState() {
    super.initState();
    _selectedPresetIndex = 0;
    _schematic = sampleCircuits[0].schematic;
    _analysis = CircuitAnalysisResult.analyze(_schematic);
  }

  void _applySchematic(Schematic next, {bool recordUndo = true}) {
    setState(() {
      if (recordUndo) {
        _undoStack.add(_schematic);
        if (_undoStack.length > 40) {
          _undoStack.removeAt(0);
        }
      }
      _schematic = next;
      _hasCustomEdits = true;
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
      _schematic = preset.schematic;
      _analysis = CircuitAnalysisResult.analyze(_schematic);
      _clearHighlights();
    });
  }

  void _clearCircuit() {
    _applySchematic(SchematicEditor.empty());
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
                      child: Text(
                        '• ${formatSchematicQuery(q)}',
                        style: const TextStyle(fontSize: 12),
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
    _applySchematic(imported);
    _showSnack('مدار از JSON بارگذاری و تحلیل شد.');
  }

  @override
  Widget build(BuildContext context) {
    final preset = sampleCircuits[_selectedPresetIndex];

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.electrical_services_rounded, size: 22),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'تحلیلگر آموزشی مدارهای الکتریکی',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        actions: [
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
            tooltip: 'ورود / خروج JSON',
            icon: const Icon(Icons.data_object_rounded),
            onPressed: _openJsonIo,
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
          if (isWide) {
            return _buildWideLayout(preset);
          }
          return _buildNarrowLayout(preset);
        },
      ),
    );
  }

  Widget _buildTopStrips() {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                Text(
                  'مدارهای نمونه:',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
                for (var i = 0; i < sampleCircuits.length; i++)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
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
          ),
      ],
    );
  }

  Widget _buildCanvasArea(CircuitPreset preset) {
    final selectedPart = _findPart(_selectedPartId);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_analysis.isValid) ...[
            ErrorBanner(
              title: _analysis.errorTitle ?? 'خطا در تحلیل مدار',
              message: _analysis.errorMessage ?? '',
              involvedIds: _analysis.involvedIds,
            ),
            const SizedBox(height: 10),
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
              onPartSelected: _handlePartSelected,
              onNodeSelected: _handleNodeSelected,
              onGridTap: _handleGroundPlaced,
              onWireCompleted: _handleWireCompleted,
              onDeleteAt: _handleDeleteAt,
              onTwoPinPartPlaced: _handleTwoPinPartPlaced,
            ),
          ),
          const SizedBox(height: 8),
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
                  selectedPartId: _selectedPartId,
                  highlightedNodes: _highlightedNodes,
                  onPartTap: _handlePartSelected,
                  onNodeTap: _handleNodeSelected,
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
        _buildTopStrips(),
        Expanded(
          child: Row(
            children: [
              Expanded(child: _buildCanvasArea(preset)),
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

  Widget _buildNarrowLayout(CircuitPreset preset) {
    final colorScheme = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          _buildTopStrips(),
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
                _buildCanvasArea(preset),
                ResultsPanel(
                  analysis: _analysis,
                  selectedPartId: _selectedPartId,
                  highlightedNodes: _highlightedNodes,
                  onPartTap: _handlePartSelected,
                  onNodeTap: _handleNodeSelected,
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              valueText.isEmpty ? part.id : '${part.id} ($valueText)',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
                color: colorScheme.primary,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              partTypeShortLabel(part.type),
              style: const TextStyle(fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (part.type != PartType.gnd)
            TextButton.icon(
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('ویرایش'),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            ),
          if (onSwap != null)
            IconButton(
              tooltip: 'جابه‌جایی پین‌ها (+ / −)',
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
              onPressed: onSwap,
              visualDensity: VisualDensity.compact,
            ),
          IconButton(
            tooltip: 'حذف المان',
            icon: Icon(
              Icons.delete_outline,
              size: 18,
              color: colorScheme.error,
            ),
            onPressed: onDelete,
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            tooltip: 'بستن',
            icon: const Icon(Icons.close, size: 17),
            onPressed: onDismiss,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _PresetInfoBar extends StatelessWidget {
  const _PresetInfoBar({
    required this.preset,
    required this.isCustom,
  });

  final CircuitPreset preset;
  final bool isCustom;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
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
              color: isCustom
                  ? colorScheme.tertiaryContainer
                  : colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              isCustom ? 'مدار سفارشی' : preset.category,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isCustom
                    ? colorScheme.onTertiaryContainer
                    : colorScheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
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
