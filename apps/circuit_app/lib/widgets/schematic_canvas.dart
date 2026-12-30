import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/grid_geometry.dart';
import 'schematic_painter.dart';

enum EditorTool {
  select,
  wire,
  delete,
  resistor,
  voltageSource,
  currentSource,
  vcvs,
  vccs,
  ccvs,
  cccs,
  ground,
}

extension EditorToolPartType on EditorTool {
  PartType? get partType {
    switch (this) {
      case EditorTool.resistor:
        return PartType.r;
      case EditorTool.voltageSource:
        return PartType.v;
      case EditorTool.currentSource:
        return PartType.i;
      case EditorTool.vcvs:
        return PartType.vcvs;
      case EditorTool.vccs:
        return PartType.vccs;
      case EditorTool.ccvs:
        return PartType.ccvs;
      case EditorTool.cccs:
        return PartType.cccs;
      case EditorTool.ground:
        return PartType.gnd;
      case EditorTool.select:
      case EditorTool.wire:
      case EditorTool.delete:
        return null;
    }
  }

  bool get isPartPlacement => partType != null;
}

class SchematicCanvas extends StatefulWidget {
  const SchematicCanvas({
    super.key,
    required this.schematic,
    this.nodeOfPoint,
    this.solution,
    this.selectedPartId,
    this.highlightedPartIds = const {},
    this.highlightedNodes = const {},
    this.errorIds = const {},
    this.activeTool = EditorTool.select,
    this.editMode = false,
    this.showNodeBadges = true,
    this.onPartSelected,
    this.onNodeSelected,
    this.onGridTap,
    this.onWireCompleted,
    this.onDeleteAt,
    this.onTwoPinPartPlaced,
  });

  final Schematic schematic;
  final Map<GridPoint, String>? nodeOfPoint;
  final Solution? solution;
  final String? selectedPartId;
  final Set<String> highlightedPartIds;
  final Set<String> highlightedNodes;
  final Set<String> errorIds;
  final EditorTool activeTool;
  final bool editMode;
  final bool showNodeBadges;
  final ValueChanged<String?>? onPartSelected;
  final ValueChanged<String?>? onNodeSelected;
  final ValueChanged<GridPoint>? onGridTap;
  final ValueChanged<List<GridPoint>>? onWireCompleted;
  final void Function(Offset canvasPos, GridPoint gridPoint, SchematicPart? part, int? wireIndex)?
      onDeleteAt;
  final void Function(PartType type, GridPoint start, GridPoint end)?
      onTwoPinPartPlaced;

  @override
  State<SchematicCanvas> createState() => _SchematicCanvasState();
}

class _SchematicCanvasState extends State<SchematicCanvas> {
  final TransformationController _transformController =
      TransformationController();
  GridPoint? _hoverPoint;
  GridPoint? _draftStart;

  @override
  void didUpdateWidget(covariant SchematicCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeTool != widget.activeTool ||
        oldWidget.editMode != widget.editMode) {
      _draftStart = null;
    }
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _resetZoom() {
    _transformController.value = Matrix4.identity();
  }

  SchematicPart? _hitTestPart(Offset position, GridGeometry geometry) {
    const threshold = 24.0;
    SchematicPart? best;
    var bestDist = double.infinity;

    for (final part in widget.schematic.parts) {
      final double d;
      if (part.type == PartType.gnd) {
        final p = geometry.toOffset(part.pins[0]) + const Offset(0, 10);
        d = (position - p).distance;
      } else {
        final a = geometry.toOffset(part.pins[0]);
        final b = geometry.toOffset(part.pins[1]);
        d = distanceToSegment(position, a, b);
      }
      if (d <= threshold && d < bestDist) {
        best = part;
        bestDist = d;
      }
    }
    return best;
  }

  int? _hitTestWire(Offset position, GridGeometry geometry) {
    const threshold = 12.0;
    for (var i = 0; i < widget.schematic.wires.length; i++) {
      final wire = widget.schematic.wires[i];
      for (var j = 0; j < wire.length - 1; j++) {
        final a = geometry.toOffset(wire[j]);
        final b = geometry.toOffset(wire[j + 1]);
        if (distanceToSegment(position, a, b) <= threshold) {
          return i;
        }
      }
    }
    return null;
  }

  void _handleTap(TapUpDetails details, GridGeometry geometry) {
    final pos = details.localPosition;
    final snapped = geometry.snapToGrid(pos);

    if (!widget.editMode || widget.activeTool == EditorTool.select) {
      final hitPart = _hitTestPart(pos, geometry);
      if (hitPart != null) {
        widget.onPartSelected?.call(hitPart.id);
        return;
      }
      final wireIdx = _hitTestWire(pos, geometry);
      if (wireIdx != null && widget.nodeOfPoint != null) {
        final pt = widget.schematic.wires[wireIdx].first;
        final node = widget.nodeOfPoint![pt];
        widget.onNodeSelected?.call(node);
        return;
      }
      widget.onPartSelected?.call(null);
      return;
    }

    if (widget.activeTool == EditorTool.delete) {
      final hitPart = _hitTestPart(pos, geometry);
      final wireIdx = hitPart == null ? _hitTestWire(pos, geometry) : null;
      widget.onDeleteAt?.call(pos, snapped, hitPart, wireIdx);
      return;
    }

    if (widget.activeTool == EditorTool.ground) {
      widget.onGridTap?.call(snapped);
      return;
    }

    if (widget.activeTool == EditorTool.wire) {
      if (_draftStart == null) {
        setState(() => _draftStart = snapped);
      } else if (_draftStart != snapped) {
        final path = orthogonalPath(_draftStart!, snapped);
        setState(() => _draftStart = null);
        widget.onWireCompleted?.call(path);
      } else {
        setState(() => _draftStart = null);
      }
      return;
    }

    final partType = widget.activeTool.partType;
    if (partType != null && partType != PartType.gnd) {
      if (_draftStart == null) {
        setState(() => _draftStart = snapped);
      } else if (_draftStart != snapped) {
        final start = _draftStart!;
        setState(() => _draftStart = null);
        widget.onTwoPinPartPlaced?.call(partType, start, snapped);
      } else {
        setState(() => _draftStart = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final geometry = GridGeometry.forSchematic(
      widget.schematic,
      minCols: widget.editMode ? 14 : 12,
      minRows: widget.editMode ? 8 : 6,
    );
    final canvasSize = geometry.canvasSize;

    final draftWirePoints = (widget.editMode &&
            widget.activeTool == EditorTool.wire &&
            _draftStart != null &&
            _hoverPoint != null &&
            _draftStart != _hoverPoint)
        ? orthogonalPath(_draftStart!, _hoverPoint!)
        : const <GridPoint>[];

    final painter = SchematicPainter(
      schematic: widget.schematic,
      geometry: geometry,
      colorScheme: colorScheme,
      nodeOfPoint: widget.nodeOfPoint,
      solution: widget.solution,
      selectedPartId: widget.selectedPartId,
      highlightedPartIds: widget.highlightedPartIds,
      highlightedNodes: widget.highlightedNodes,
      errorIds: widget.errorIds,
      hoverPoint: _hoverPoint,
      draftWirePoints: draftWirePoints,
      draftPinStart: _draftStart,
      showNodeBadges: widget.showNodeBadges,
      editMode: widget.editMode,
    );

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.surface,
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: InteractiveViewer(
                  transformationController: _transformController,
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(180),
                  minScale: 0.4,
                  maxScale: 3.0,
                  child: MouseRegion(
                    cursor: widget.editMode &&
                            widget.activeTool != EditorTool.select
                        ? SystemMouseCursors.precise
                        : SystemMouseCursors.grab,
                    onHover: widget.editMode
                        ? (event) {
                            final snapped =
                                geometry.snapToGrid(event.localPosition);
                            if (snapped != _hoverPoint) {
                              setState(() => _hoverPoint = snapped);
                            }
                          }
                        : null,
                    onExit: widget.editMode
                        ? (_) => setState(() => _hoverPoint = null)
                        : null,
                    child: GestureDetector(
                      onTapUp: (details) => _handleTap(details, geometry),
                      child: CustomPaint(
                        size: canvasSize,
                        painter: painter,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 10,
            right: 10,
            child: Material(
              color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(8),
              elevation: 1,
              child: IconButton(
                tooltip: 'بازنشانی بزرگ‌نمایی',
                icon: const Icon(Icons.center_focus_strong, size: 19),
                onPressed: _resetZoom,
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
          if (widget.editMode && _draftStart != null)
            Positioned(
              bottom: 12,
              left: 12,
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Chip(
                  avatar: const Icon(Icons.touch_app, size: 16),
                  label: Text(
                    widget.activeTool == EditorTool.wire
                        ? 'نقطه دوم سیم را انتخاب کنید (${_draftStart!.x}, ${_draftStart!.y})'
                        : 'پین دوم المان را انتخاب کنید (${_draftStart!.x}, ${_draftStart!.y})',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onDeleted: () => setState(() => _draftStart = null),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
