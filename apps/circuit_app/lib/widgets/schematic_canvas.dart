import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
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
    this.showReferenceArrows = true,
    this.fitKey,
    this.obscuredInsets = EdgeInsets.zero,
    this.onPartSelected,
    this.onNodeSelected,
    this.onWireSelected,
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
  final bool showReferenceArrows;

  /// When this value changes (e.g. preset switch or JSON import), the viewport
  /// automatically re-fits the schematic to the available space.
  final Object? fitKey;

  /// Insets overlaid by floating UI (e.g. dock or bottom sheet). Added to fit
  /// padding without triggering re-fit on inset changes alone.
  final EdgeInsets obscuredInsets;
  final ValueChanged<String?>? onPartSelected;
  final ValueChanged<String?>? onNodeSelected;
  final ValueChanged<int>? onWireSelected;
  final ValueChanged<GridPoint>? onGridTap;
  final ValueChanged<List<GridPoint>>? onWireCompleted;
  final void Function(
    Offset canvasPos,
    GridPoint gridPoint,
    SchematicPart? part,
    int? wireIndex,
  )?
  onDeleteAt;
  final void Function(PartType type, GridPoint start, GridPoint end)?
  onTwoPinPartPlaced;

  @override
  State<SchematicCanvas> createState() => _SchematicCanvasState();
}

class _SchematicCanvasState extends State<SchematicCanvas> {
  static const EdgeInsets _fitPadding = EdgeInsets.fromLTRB(16, 20, 16, 16);

  final TransformationController _transformController =
      TransformationController();
  GridPoint? _hoverPoint;
  GridPoint? _draftStart;

  Size? _lastViewportSize;
  Object? _lastFitKey;
  bool _needsFit = true;
  bool _fitScheduled = false;
  Size? _pendingViewportSize;
  Rect? _pendingContentBounds;
  Rect? _latestContentBounds;

  @override
  void didUpdateWidget(covariant SchematicCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeTool != widget.activeTool ||
        oldWidget.editMode != widget.editMode) {
      _draftStart = null;
    }
    if (oldWidget.fitKey != widget.fitKey) {
      _needsFit = true;
    }
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  EdgeInsets get _effectiveFitPadding => _fitPadding + widget.obscuredInsets;

  double _computeFitScale(Size viewportSize, Rect contentBounds) {
    final padding = _effectiveFitPadding;
    final availW = math.max(1.0, viewportSize.width - padding.horizontal);
    final availH = math.max(1.0, viewportSize.height - padding.vertical);
    final contentW = math.max(1.0, contentBounds.width);
    final contentH = math.max(1.0, contentBounds.height);
    return math.min(1.0, math.min(availW / contentW, availH / contentH));
  }

  Matrix4 _computeFitTransform(Size viewportSize, Rect contentBounds) {
    final padding = _effectiveFitPadding;
    final scale = _computeFitScale(viewportSize, contentBounds);
    final tx =
        padding.left +
        (viewportSize.width -
                padding.horizontal -
                contentBounds.width * scale) /
            2 -
        contentBounds.left * scale;
    final ty =
        padding.top +
        (viewportSize.height -
                padding.vertical -
                contentBounds.height * scale) /
            2 -
        contentBounds.top * scale;
    return Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(2, 2, 1.0)
      ..setEntry(0, 3, tx)
      ..setEntry(1, 3, ty);
  }

  void _scheduleAutoFit(Size viewportSize, Rect contentBounds) {
    _pendingViewportSize = viewportSize;
    _pendingContentBounds = contentBounds;
    if (_fitScheduled) return;
    _fitScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fitScheduled = false;
      if (!mounted) return;
      final size = _pendingViewportSize;
      final bounds = _pendingContentBounds;
      if (size == null || bounds == null) return;
      _transformController.value = _computeFitTransform(size, bounds);
    });
  }

  void _resetZoom() {
    final size = _lastViewportSize;
    final bounds = _latestContentBounds;
    if (size == null || bounds == null) {
      _transformController.value = Matrix4.identity();
      return;
    }
    _transformController.value = _computeFitTransform(size, bounds);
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
      if (wireIdx != null) {
        if (widget.nodeOfPoint != null) {
          final pt = widget.schematic.wires[wireIdx].first;
          final node = widget.nodeOfPoint![pt];
          if (node != null) {
            widget.onNodeSelected?.call(node);
          }
        }
        widget.onWireSelected?.call(wireIdx);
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
    final tokens = AppTokens.of(context);
    final geometry = GridGeometry.forSchematic(
      widget.schematic,
      minCols: widget.editMode ? 14 : 12,
      minRows: widget.editMode ? 8 : 6,
    );
    final canvasSize = geometry.canvasSize;

    final draftWirePoints =
        (widget.editMode &&
            widget.activeTool == EditorTool.wire &&
            _draftStart != null &&
            _hoverPoint != null &&
            _draftStart != _hoverPoint)
        ? orthogonalPath(_draftStart!, _hoverPoint!)
        : const <GridPoint>[];

    final contentBounds = SchematicPainter.computeContentBounds(
      schematic: widget.schematic,
      geometry: geometry,
      nodeOfPoint: widget.nodeOfPoint,
      solution: widget.solution,
      showNodeBadges: widget.showNodeBadges,
      showReferenceArrows: widget.showReferenceArrows,
    );
    _latestContentBounds = contentBounds;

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
      showReferenceArrows: widget.showReferenceArrows,
      editMode: widget.editMode,
      wireColor: tokens.wire,
      incompleteColor: tokens.warning,
      incompleteFill: tokens.warningContainer,
    );

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(
              color: colorScheme.surface,
              child: ClipRect(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final viewportSize = Size(
                      constraints.maxWidth.isFinite ? constraints.maxWidth : 0,
                      constraints.maxHeight.isFinite
                          ? constraints.maxHeight
                          : 0,
                    );
                    final hasViewport =
                        viewportSize.width > 0 && viewportSize.height > 0;
                    final fitScale = hasViewport
                        ? _computeFitScale(viewportSize, contentBounds)
                        : 1.0;

                    if (hasViewport &&
                        (_needsFit ||
                            _lastViewportSize != viewportSize ||
                            _lastFitKey != widget.fitKey)) {
                      _needsFit = false;
                      _lastViewportSize = viewportSize;
                      _lastFitKey = widget.fitKey;
                      _scheduleAutoFit(viewportSize, contentBounds);
                    }

                    return InteractiveViewer(
                      transformationController: _transformController,
                      constrained: false,
                      boundaryMargin: const EdgeInsets.all(240),
                      minScale: math.min(0.25, fitScale),
                      maxScale: 3.0,
                      child: MouseRegion(
                        cursor:
                            widget.editMode &&
                                widget.activeTool != EditorTool.select
                            ? SystemMouseCursors.precise
                            : SystemMouseCursors.grab,
                        onHover: widget.editMode
                            ? (event) {
                                final snapped = geometry.snapToGrid(
                                  event.localPosition,
                                );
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
                    );
                  },
                ),
              ),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: Material(
              color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(10),
              elevation: 1,
              child: IconButton(
                tooltip: 'بازنشانی بزرگ‌نمایی',
                icon: const Icon(Icons.fit_screen_rounded, size: 20),
                onPressed: _resetZoom,
                style: IconButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
              ),
            ),
          ),
          if (widget.editMode && _draftStart != null)
            Positioned(
              bottom: 12 + widget.obscuredInsets.bottom,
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
