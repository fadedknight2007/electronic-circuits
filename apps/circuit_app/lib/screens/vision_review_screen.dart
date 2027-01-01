import 'dart:convert';
import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';
import 'package:circuit_vision/circuit_vision.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';

import '../state/schematic_editor.dart';
import '../utils/equation_formatter.dart';
import '../utils/typography.dart';
import '../utils/vision_warnings.dart';
import '../widgets/part_inspector_dialog.dart';
import '../widgets/schematic_canvas.dart';
import '../widgets/vision_json_import_dialog.dart';
import '../widgets/vision_source_overlay.dart';

/// Full-screen Persian RTL review page for inspecting and fixing a vision-built
/// draft [Schematic] before applying it to the main editor.
///
/// Returns the edited draft [Schematic] only when the user confirms
/// «اعمال به مدار». Cancelling or navigating back returns `null` without
/// mutating the caller's schematic.
class VisionReviewScreen extends StatefulWidget {
  const VisionReviewScreen({
    super.key,
    this.initialInput,
    this.initialFixtureId = 'clean',
    this.sourceImage,
    this.visionConfig,
  });

  final VisionInput? initialInput;
  final String initialFixtureId;
  final ImageProvider? sourceImage;
  final VisionConfig? visionConfig;

  @override
  State<VisionReviewScreen> createState() => _VisionReviewScreenState();
}

class _VisionReviewScreenState extends State<VisionReviewScreen> {
  String? _activeFixtureId;
  VisionInput? _input;
  VisionResult? _result;
  late Schematic _draftSchematic;
  Set<String> _unresolvedPolarityIds = <String>{};
  Set<String> _deletedPartIds = <String>{};

  String? _selectedPartId;
  int? _selectedWarningIndex;
  PixelBox? _highlightedBox;
  int _canvasFitVersion = 0;

  // On narrow screens toggle between source boxes overlay and draft schematic.
  int _mobileCanvasTab = 0; // 0 = source overlay, 1 = draft schematic

  bool _loading = false;
  bool _didLoadInitial = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _draftSchematic = SchematicEditor.empty();
    if (widget.initialInput != null) {
      _applyVisionInput(widget.initialInput!, fixtureId: null);
      _didLoadInitial = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didLoadInitial) {
      _didLoadInitial = true;
      _loadFixture(widget.initialFixtureId, fromInit: true);
    }
  }

  void _applyVisionInput(VisionInput input, {required String? fixtureId}) {
    final result = buildSchematic(input, config: widget.visionConfig);
    final polarityIds = <String>{
      for (final w in result.warnings)
        if (w.code == VisionWarningCode.polarityUnknown) ...w.partIds,
    };
    setState(() {
      _activeFixtureId = fixtureId;
      _input = input;
      _result = result;
      _draftSchematic = result.schematic;
      _unresolvedPolarityIds = polarityIds;
      _deletedPartIds = <String>{};
      _selectedPartId = null;
      _selectedWarningIndex = null;
      _highlightedBox = null;
      _canvasFitVersion++;
      _loading = false;
      _loadError = null;
    });
  }

  Future<void> _loadFixture(String fixtureId, {bool fromInit = false}) async {
    final fixture = kVisionFixtures.firstWhere(
      (f) => f.id == fixtureId,
      orElse: () => kVisionFixtures.first,
    );
    final bundle = DefaultAssetBundle.of(context);
    if (fromInit) {
      _loading = true;
      _loadError = null;
    } else {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final raw = await bundle.loadString(fixture.assetPath);
      final decoded = jsonDecode(raw);
      final input = VisionInput.fromJson(decoded);
      if (!mounted) return;
      _applyVisionInput(input, fixtureId: fixture.id);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'بارگذاری نمونه «${fixture.title}» انجام نشد: $e';
      });
    }
  }

  Future<void> _openDebugJsonImport() async {
    if (!kDebugMode) return;
    final imported = await showVisionJsonImportDialog(context);
    if (!mounted || imported == null) return;
    _applyVisionInput(imported, fixtureId: null);
  }

  SchematicPart? _findDraftPart(String? id) {
    if (id == null) return null;
    for (final p in _draftSchematic.parts) {
      if (p.id == id) return p;
    }
    return null;
  }

  void _selectPart(String? partId) {
    final box = partId != null ? _result?.sourceBoxes[partId] : null;
    setState(() {
      _selectedPartId = partId;
      _highlightedBox = box;
      _selectedWarningIndex = null;
    });
  }

  void _selectWarning(int index, VisionWarning warning) {
    String? partToSelect;
    for (final id in warning.partIds) {
      if (_findDraftPart(id) != null) {
        partToSelect = id;
        break;
      }
    }
    final box = warning.box ??
        (partToSelect != null ? _result?.sourceBoxes[partToSelect] : null);
    setState(() {
      _selectedWarningIndex = index;
      _selectedPartId = partToSelect;
      _highlightedBox = box;
    });
  }

  Future<void> _editPart(SchematicPart part) async {
    final action = await showPartInspectorDialog(
      context,
      schematic: _draftSchematic,
      part: part,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case UpdatePartAction(:final part):
        setState(() {
          _draftSchematic = SchematicEditor.updatePart(_draftSchematic, part);
        });
      case SwapPinsAction(:final partId):
        _flipPolarity(partId);
      case RotateOpampAction(:final partId):
        setState(() {
          _draftSchematic = SchematicEditor.rotateOpamp(
            _draftSchematic,
            partId,
          );
        });
      case DeletePartAction(:final partId):
        await _deletePartCascade(partId);
    }
  }

  void _flipPolarity(String partId) {
    setState(() {
      _draftSchematic = SchematicEditor.swapPartPins(_draftSchematic, partId);
    });
  }

  void _confirmPolarity(String partId) {
    setState(() {
      _unresolvedPolarityIds = {
        for (final id in _unresolvedPolarityIds)
          if (id != partId) id,
      };
    });
  }

  Future<void> _deletePartCascade(String partId) async {
    final impact = SchematicEditor.analyzeDeletion(_draftSchematic, partId);
    if (impact.hasReferences) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 22),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'تایید حذف المان وابسته‌دار',
                    style: TextStyle(fontSize: 16),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'با حذف "$partId"، منابع وابسته زیر نیز از پیش‌نویس حذف می‌شوند:',
                    style: const TextStyle(fontSize: 13),
                  ),
                  if (impact.dependentPartIds.isNotEmpty) ...[
                    const SizedBox(height: 8),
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
                                style: engineeringTextStyle(fontSize: 12),
                              ),
                              visualDensity: VisualDensity.compact,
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
                child: const Text('حذف موارد مرتبط'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || confirmed != true) return;
    }

    final beforeIds = {for (final p in _draftSchematic.parts) p.id};
    final next = SchematicEditor.removePartCascade(_draftSchematic, partId);
    final afterIds = {for (final p in next.parts) p.id};
    final removedIds = beforeIds.difference(afterIds);
    setState(() {
      _draftSchematic = next;
      _deletedPartIds = {..._deletedPartIds, ...removedIds};
      _unresolvedPolarityIds = {
        for (final id in _unresolvedPolarityIds)
          if (!removedIds.contains(id)) id,
      };
      if (_selectedPartId != null && removedIds.contains(_selectedPartId)) {
        _selectedPartId = null;
        _highlightedBox = null;
      }
    });
  }

  List<GridPoint> _suggestGroundPoints() {
    final pts = <GridPoint>[];
    final seen = <GridPoint>{};
    void add(GridPoint p) {
      if (seen.add(p)) pts.add(p);
    }

    // Suggest bottom-most pins of voltage/current sources first, then all pins.
    final sortedParts = [..._draftSchematic.parts]
      ..sort((a, b) {
        final ay = a.pins.map((p) => p.y).reduce(math.max);
        final by = b.pins.map((p) => p.y).reduce(math.max);
        return by.compareTo(ay);
      });
    for (final p in sortedParts) {
      if (p.type == PartType.gnd) continue;
      if (p.pins.length >= 2) {
        final bottom = p.pins[0].y >= p.pins[1].y ? p.pins[0] : p.pins[1];
        add(bottom);
      } else if (p.pins.isNotEmpty) {
        add(p.pins.first);
      }
    }
    if (pts.isEmpty) {
      add(const GridPoint(0, 0));
    }
    return pts.take(6).toList();
  }

  Future<void> _addGround() async {
    final suggestions = _suggestGroundPoints();
    final initial = suggestions.first;
    final xController = TextEditingController(text: '${initial.x}');
    final yController = TextEditingController(text: '${initial.y}');
    String? errorText;

    final chosen = await showDialog<GridPoint>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.power_input_rounded, size: 22),
                SizedBox(width: 8),
                Text('افزودن گره زمین (GND)', style: TextStyle(fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'مختصات اتصال گره زمین را انتخاب یا وارد کنید:',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final pt in suggestions)
                        ActionChip(
                          label: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              '(${pt.x}, ${pt.y})',
                              style: engineeringTextStyle(fontSize: 11.5),
                            ),
                          ),
                          onPressed: () {
                            xController.text = '${pt.x}';
                            yController.text = '${pt.y}';
                            setDialogState(() => errorText = null);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: xController,
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                            ),
                            style: engineeringTextStyle(fontSize: 13),
                            decoration: const InputDecoration(
                              labelText: 'x',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: yController,
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                            ),
                            style: engineeringTextStyle(fontSize: 13),
                            decoration: const InputDecoration(
                              labelText: 'y',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('انصراف'),
              ),
              FilledButton(
                onPressed: () {
                  final gx = int.tryParse(xController.text.trim());
                  final gy = int.tryParse(yController.text.trim());
                  if (gx == null || gy == null) {
                    setDialogState(
                      () => errorText = 'مختصات باید عدد صحیح باشند.',
                    );
                    return;
                  }
                  Navigator.of(context).pop(GridPoint(gx, gy));
                },
                child: const Text('افزودن'),
              ),
            ],
          ),
        ),
      ),
    );

    xController.dispose();
    yController.dispose();

    if (!mounted || chosen == null) return;
    final res = SchematicEditor.addPart(
      _draftSchematic,
      type: PartType.gnd,
      pins: [chosen],
    );
    setState(() {
      _draftSchematic = res.schematic;
      _selectedPartId = res.part.id;
      _highlightedBox = null;
      _canvasFitVersion++;
    });
  }

  Future<void> _confirmApply() async {
    final checks = VisionDraftChecks.fromDraft(
      draft: _draftSchematic,
      unresolvedPolarityIds: _unresolvedPolarityIds,
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colorScheme = Theme.of(context).colorScheme;
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.check_circle_outline_rounded, size: 22),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'تایید اعمال به مدار',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'مدار فعلی ویرایشگر با این پیش‌نویس جایگزین می‌شود. این عمل در یک مرحله واگرد (Undo) قابل بازگشت است.',
                    style: TextStyle(fontSize: 13),
                  ),
                  if (checks.hasUnresolvedItems) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFFD97706).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'موارد حل‌نشده در پیش‌نویس (اعمال همچنان مجاز است):',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF92400E),
                            ),
                          ),
                          const SizedBox(height: 4),
                          if (!checks.hasGround)
                            const Text(
                              '• گره زمین (GND) اضافه نشده است.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          if (checks.missingValueIds.isNotEmpty)
                            Text(
                              '• مقدار نامشخص: ${checks.missingValueIds.join(', ')}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          if (checks.missingControlIds.isNotEmpty)
                            Text(
                              '• کنترل نامشخص: ${checks.missingControlIds.join(', ')}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          if (checks.unresolvedPolarityIds.isNotEmpty)
                            Text(
                              '• قطبیت تاییدنشده: ${checks.unresolvedPolarityIds.join(', ')}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          const SizedBox(height: 4),
                          const Text(
                            'ویرایشگر این موارد را برای تکمیل برجسته خواهد کرد.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF92400E),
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
                  backgroundColor: colorScheme.primary,
                ),
                child: const Text('اعمال'),
              ),
            ],
          ),
        );
      },
    );

    if (!mounted || confirmed != true) return;
    Navigator.of(context).pop(_draftSchematic);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final checks = VisionDraftChecks.fromDraft(
      draft: _draftSchematic,
      unresolvedPolarityIds: _unresolvedPolarityIds,
    );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'بررسی تشخیص تصویر',
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
          ),
          actions: [
            if (kDebugMode)
              IconButton(
                tooltip: 'ورود JSON (دیباگ)',
                icon: const Icon(Icons.data_object_rounded),
                onPressed: _openDebugJsonImport,
              ),
          ],
        ),
        body: Column(
          children: [
            _buildFixtureBar(colorScheme),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _loadError != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _loadError!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colorScheme.error),
                            ),
                          ),
                        )
                      : (_input == null || _result == null)
                          ? const SizedBox.shrink()
                          : LayoutBuilder(
                              builder: (context, constraints) {
                                final isWide = constraints.maxWidth >= 900;
                                if (isWide) {
                                  return _buildWideBody(checks, colorScheme);
                                }
                                return _buildNarrowBody(checks, colorScheme);
                              },
                            ),
            ),
            _buildBottomBar(colorScheme),
          ],
        ),
      ),
    );
  }

  Widget _buildFixtureBar(ColorScheme colorScheme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
              'نمونه‌ها:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 8),
            for (final fixture in kVisionFixtures)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(
                  label: Text(
                    fixture.title,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  selected: _activeFixtureId == fixture.id,
                  onSelected: (_) => _loadFixture(fixture.id),
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildWideBody(VisionDraftChecks checks, ColorScheme colorScheme) {
    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _sectionLabel('تصویر و کادرهای تشخیص'),
                            const SizedBox(height: 6),
                            Expanded(child: _buildSourceOverlay()),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _sectionLabel('پیش‌نویس مدار'),
                            const SizedBox(height: 6),
                            Expanded(child: _buildDraftCanvas()),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _buildSelectedPartPanel(colorScheme),
              ],
            ),
          ),
        ),
        Container(
          width: 400,
          decoration: BoxDecoration(
            color: colorScheme.surface,
            border: BorderDirectional(
              start: BorderSide(color: colorScheme.outlineVariant),
            ),
          ),
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _buildDraftChecksCard(checks, colorScheme),
              const SizedBox(height: 12),
              _buildWarningsCard(colorScheme),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNarrowBody(VisionDraftChecks checks, ColorScheme colorScheme) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment<int>(
                  value: 0,
                  icon: Icon(Icons.crop_free_rounded, size: 16),
                  label: Text('کادرها', style: TextStyle(fontSize: 12)),
                ),
                ButtonSegment<int>(
                  value: 1,
                  icon: Icon(Icons.schema_outlined, size: 16),
                  label: Text('پیش‌نویس', style: TextStyle(fontSize: 12)),
                ),
              ],
              selected: {_mobileCanvasTab},
              onSelectionChanged: (sel) =>
                  setState(() => _mobileCanvasTab = sel.first),
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: SizedBox(
            height: 220,
            child: _mobileCanvasTab == 0
                ? _buildSourceOverlay()
                : _buildDraftCanvas(),
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
            children: [
              _buildSelectedPartPanel(colorScheme),
              const SizedBox(height: 10),
              _buildDraftChecksCard(checks, colorScheme),
              const SizedBox(height: 10),
              _buildWarningsCard(colorScheme),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sectionLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildSourceOverlay() {
    return VisionSourceOverlay(
      input: _input!,
      result: _result!,
      sourceImage: widget.sourceImage,
      selectedPartId: _selectedPartId,
      highlightedBox: _highlightedBox,
      deletedPartIds: _deletedPartIds,
      unresolvedPolarityIds: _unresolvedPolarityIds,
      onBoxTap: (id) {
        if (_findDraftPart(id) != null) {
          _selectPart(id);
        } else {
          setState(() {
            _selectedPartId = null;
            _highlightedBox = _result!.sourceBoxes[id];
          });
        }
      },
    );
  }

  Widget _buildDraftCanvas() {
    return SchematicCanvas(
      schematic: _draftSchematic,
      selectedPartId: _selectedPartId,
      highlightedPartIds:
          _selectedPartId != null ? {_selectedPartId!} : const {},
      showNodeBadges: false,
      showReferenceArrows: true,
      fitKey: _canvasFitVersion,
      onPartSelected: _selectPart,
    );
  }

  Widget _buildSelectedPartPanel(ColorScheme colorScheme) {
    final part = _findDraftPart(_selectedPartId);
    if (part == null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Text(
              'یک المان یا هشدار را انتخاب کنید تا ویرایش شود.',
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            OutlinedButton.icon(
              onPressed: _addGround,
              icon: const Icon(Icons.power_input_rounded, size: 16),
              label: const Text('افزودن زمین'),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
      );
    }

    final isPolarityUnresolved = _unresolvedPolarityIds.contains(part.id);
    final isMissingValue = part.type != PartType.gnd && part.value == null;
    final isMissingControl =
        part.type.controlKind != ControlKind.none && part.control == null;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colorScheme.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  part.id,
                  style: engineeringTextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.primary,
                  ),
                ),
              ),
              Text(
                partTypeShortLabel(part.type),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (part.type != PartType.gnd)
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    part.value != null
                        ? formatPartValue(part.type, part.value)
                        : 'value: ?',
                    style: engineeringTextStyle(
                      fontSize: 12,
                      color: isMissingValue
                          ? const Color(0xFFB45309)
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  '(${(part.confidence * 100).round()}%)',
                  style: engineeringTextStyle(
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (isMissingControl)
                _statusChip('کنترل نامشخص', const Color(0xFF7C3AED)),
              if (isPolarityUnresolved)
                _statusChip('قطبیت نامشخص', const Color(0xFFD97706)),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (part.type != PartType.gnd)
                FilledButton.tonalIcon(
                  onPressed: () => _editPart(part),
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: const Text('ویرایش مقدار / کنترل'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              if (part.type.pinCount == 2)
                OutlinedButton.icon(
                  onPressed: () => _flipPolarity(part.id),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                  label: const Text('وارونه‌سازی قطبیت'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              if (isPolarityUnresolved)
                FilledButton.icon(
                  onPressed: () => _confirmPolarity(part.id),
                  icon: const Icon(Icons.verified_outlined, size: 16),
                  label: const Text('تایید قطبیت'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              OutlinedButton.icon(
                onPressed: () => _deletePartCascade(part.id),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 16,
                  color: colorScheme.error,
                ),
                label: Text(
                  'حذف',
                  style: TextStyle(color: colorScheme.error),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
              OutlinedButton.icon(
                onPressed: _addGround,
                icon: const Icon(Icons.power_input_rounded, size: 16),
                label: const Text('افزودن زمین'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDraftChecksCard(
    VisionDraftChecks checks,
    ColorScheme colorScheme,
  ) {
    final allClear = !checks.hasUnresolvedItems;
    return Card(
      key: const Key('vision_draft_checks_card'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: allClear
              ? const Color(0xFF0F766E).withValues(alpha: 0.45)
              : const Color(0xFFD97706).withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  allClear
                      ? Icons.task_alt_rounded
                      : Icons.fact_check_outlined,
                  size: 18,
                  color: allClear
                      ? const Color(0xFF0F766E)
                      : const Color(0xFFB45309),
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'بررسی‌های زنده پیش‌نویس',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _statusChip(
                  allClear ? 'آماده' : '${checks.unresolvedCount} مورد',
                  allClear ? const Color(0xFF0F766E) : const Color(0xFFD97706),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Ground status
            Row(
              children: [
                Icon(
                  checks.hasGround
                      ? Icons.check_circle_rounded
                      : Icons.error_outline_rounded,
                  size: 15,
                  color: checks.hasGround
                      ? const Color(0xFF0F766E)
                      : colorScheme.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    checks.hasGround
                        ? 'وضعیت زمین (GND): موجود'
                        : 'وضعیت زمین (GND): ندارد',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                if (!checks.hasGround)
                  TextButton.icon(
                    onPressed: _addGround,
                    icon: const Icon(Icons.add_rounded, size: 15),
                    label: const Text('افزودن زمین'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            // Missing values
            _buildCheckIdRow(
              label: 'مقادیر ناقص:',
              ids: checks.missingValueIds,
              emptyText: 'همه مقادیر وارد شده‌اند',
              color: const Color(0xFFB45309),
            ),
            const SizedBox(height: 6),
            // Missing controls
            _buildCheckIdRow(
              label: 'کنترل‌های ناقص:',
              ids: checks.missingControlIds,
              emptyText: 'همه کنترل‌ها مشخص شده‌اند',
              color: const Color(0xFF7C3AED),
            ),
            if (checks.unresolvedPolarityIds.isNotEmpty) ...[
              const SizedBox(height: 6),
              _buildCheckIdRow(
                label: 'قطبیت تاییدنشده:',
                ids: checks.unresolvedPolarityIds,
                emptyText: '',
                color: const Color(0xFFD97706),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCheckIdRow({
    required String label,
    required List<String> ids,
    required String emptyText,
    required Color color,
  }) {
    if (ids.isEmpty) {
      return Row(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            size: 15,
            color: Color(0xFF0F766E),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '$label $emptyText',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
        const SizedBox(height: 4),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final id in ids)
                ActionChip(
                  label: Text(
                    id,
                    style: engineeringTextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                  side: BorderSide(color: color.withValues(alpha: 0.45)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    _selectPart(id);
                    final part = _findDraftPart(id);
                    if (part != null) {
                      _editPart(part);
                    }
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWarningsCard(ColorScheme colorScheme) {
    final warnings = _result!.warnings;
    return Card(
      key: const Key('vision_result_warnings_card'),
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.document_scanner_outlined,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'هشدارهای تشخیص تصویر',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _statusChip(
                  '${warnings.length}',
                  warnings.isEmpty
                      ? const Color(0xFF0F766E)
                      : colorScheme.primary,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (warnings.isEmpty)
              const Row(
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    size: 16,
                    color: Color(0xFF0F766E),
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'هیچ هشداری از تشخیص تصویر ثبت نشده است.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              )
            else
              for (var i = 0; i < warnings.length; i++)
                _buildWarningTile(i, warnings[i], colorScheme),
          ],
        ),
      ),
    );
  }

  Widget _buildWarningTile(
    int index,
    VisionWarning warning,
    ColorScheme colorScheme,
  ) {
    final desc = describeVisionWarning(warning);
    final isSelected = _selectedWarningIndex == index;

    final bool resolvedInDraft;
    if (warning.code == VisionWarningCode.polarityUnknown &&
        warning.partIds.isNotEmpty) {
      resolvedInDraft = warning.partIds.every(
        (id) => !_unresolvedPolarityIds.contains(id),
      );
    } else if (warning.partIds.isNotEmpty) {
      resolvedInDraft = warning.partIds.every(_deletedPartIds.contains);
    } else if (warning.code == VisionWarningCode.noGround) {
      resolvedInDraft =
          _draftSchematic.parts.any((p) => p.type == PartType.gnd);
    } else {
      resolvedInDraft = false;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: isSelected
            ? colorScheme.primaryContainer.withValues(alpha: 0.55)
            : colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: Key('vision_warning_$index'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => _selectWarning(index, warning),
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected
                    ? colorScheme.primary
                    : colorScheme.outlineVariant,
                width: isSelected ? 1.5 : 1.0,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(desc.icon, size: 17, color: desc.severityColor),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        desc.title,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: resolvedInDraft
                              ? colorScheme.onSurfaceVariant
                              : desc.severityColor,
                          decoration: resolvedInDraft
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                    if (resolvedInDraft)
                      _statusChip('برطرف شد', const Color(0xFF0F766E)),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  desc.message,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                if (warning.partIds.isNotEmpty || warning.box != null) ...[
                  const SizedBox(height: 4),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        if (warning.partIds.isNotEmpty)
                          Text(
                            warning.partIds.join(', '),
                            style: engineeringTextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.primary,
                            ),
                          ),
                        if (warning.box != null)
                          Text(
                            '[${warning.box!.left.round()}, ${warning.box!.top.round()}, ${warning.box!.right.round()}, ${warning.box!.bottom.round()}]',
                            style: engineeringTextStyle(
                              fontSize: 10.5,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(null),
              child: const Text('انصراف'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              onPressed: (_input != null && _result != null)
                  ? _confirmApply
                  : null,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('اعمال به مدار'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
