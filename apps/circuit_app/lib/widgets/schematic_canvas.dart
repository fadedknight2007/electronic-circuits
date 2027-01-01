import 'dart:async';
import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/grid_geometry.dart';
import '../utils/multimeter.dart';
import '../utils/typography.dart';
import '../utils/wire_currents.dart';
import 'schematic_painter.dart';

enum EditorTool {
  select,
  wire,
  delete,
  resistor,
  capacitor,
  inductor,
  voltageSource,
  currentSource,
  acVoltage,
  acCurrent,
  vcvs,
  vccs,
  ccvs,
  cccs,
  ground,
  opamp,
}

extension EditorToolPartType on EditorTool {
  PartType? get partType {
    switch (this) {
      case EditorTool.resistor:
        return PartType.r;
      case EditorTool.capacitor:
        return PartType.c;
      case EditorTool.inductor:
        return PartType.l;
      case EditorTool.voltageSource:
      case EditorTool.acVoltage:
        return PartType.v;
      case EditorTool.currentSource:
      case EditorTool.acCurrent:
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
      case EditorTool.opamp:
        return PartType.opamp;
      case EditorTool.select:
      case EditorTool.wire:
      case EditorTool.delete:
        return null;
    }
  }

  bool get isPartPlacement => partType != null;
}

enum _HitKind { point, part, wire }

class _HitResult {
  const _HitResult.point(this.point, this.distance)
    : kind = _HitKind.point,
      part = null,
      wireIndex = null,
      wireSegA = null,
      wireSegB = null;

  const _HitResult.part(this.part, this.distance)
    : kind = _HitKind.part,
      point = null,
      wireIndex = null,
      wireSegA = null,
      wireSegB = null;

  const _HitResult.wire(
    this.wireIndex,
    this.wireSegA,
    this.wireSegB,
    this.distance,
  ) : kind = _HitKind.wire,
      point = null,
      part = null;

  final _HitKind kind;
  final double distance;
  final GridPoint? point;
  final SchematicPart? part;
  final int? wireIndex;
  final GridPoint? wireSegA;
  final GridPoint? wireSegB;
}

class _ProbeState {
  const _ProbeState({
    required this.viewportPos,
    this.nodePoint,
    this.nodeName,
    this.nodeVoltage,
    this.acNodeVoltage,
    this.part,
    this.partVoltage,
    this.partCurrent,
    this.partPower,
    this.acPartVoltage,
    this.acPartCurrent,
    this.acPartPower,
    this.isWire = false,
    this.wireCurrent,
    this.acWireCurrent,
  });

  final Offset viewportPos;
  final GridPoint? nodePoint;
  final String? nodeName;
  final double? nodeVoltage;
  final Complex? acNodeVoltage;
  final SchematicPart? part;
  final double? partVoltage;
  final double? partCurrent;
  final double? partPower;
  final Complex? acPartVoltage;
  final Complex? acPartCurrent;
  final Complex? acPartPower;
  final bool isWire;
  final WireSegmentCurrent? wireCurrent;
  final ComplexWireSegmentCurrent? acWireCurrent;
}

class SchematicCanvas extends StatefulWidget {
  const SchematicCanvas({
    super.key,
    required this.schematic,
    this.conversion,
    this.nodeOfPoint,
    this.solution,
    this.acSolution,
    this.showWireCurrents = false,
    this.selectedPartId,
    this.highlightedPartIds = const {},
    this.highlightedNodes = const {},
    this.highlightedFromStep = false,
    this.errorIds = const {},
    this.activeTool = EditorTool.select,
    this.editMode = false,
    this.showNodeBadges = true,
    this.showReferenceArrows = true,
    this.enableProbe = true,
    this.fitKey,
    this.obscuredInsets = EdgeInsets.zero,
    this.onPartSelected,
    this.onNodeSelected,
    this.onWireSelected,
    this.onGridTap,
    this.onWireCompleted,
    this.onDeleteAt,
    this.onTwoPinPartPlaced,
    this.multimeterActive = false,
    this.isVoltageOrTheveninMeterMode = false,
    this.redProbePoint,
    this.blackProbePoint,
    this.redProbeAnchor,
    this.blackProbeAnchor,
    this.meterWireMarkerOffset,
    this.onMultimeterTap,
    this.onProbeAnchorTap,
    this.onProbeAnchorDragged,
    this.onOpenMultimeter,
    this.multimeterDisabledReason,
  });

  final Schematic schematic;
  final ConversionResult? conversion;
  final Map<GridPoint, String>? nodeOfPoint;
  final Solution? solution;
  final AcSolution? acSolution;
  final bool showWireCurrents;
  final String? selectedPartId;
  final Set<String> highlightedPartIds;
  final Set<String> highlightedNodes;
  final bool highlightedFromStep;
  final Set<String> errorIds;
  final EditorTool activeTool;
  final bool editMode;
  final bool showNodeBadges;
  final bool showReferenceArrows;
  final bool enableProbe;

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
  final bool multimeterActive;
  final bool isVoltageOrTheveninMeterMode;
  final GridPoint? redProbePoint;
  final GridPoint? blackProbePoint;
  final ProbeAnchor? redProbeAnchor;
  final ProbeAnchor? blackProbeAnchor;
  final Offset? meterWireMarkerOffset;
  final void Function({
    required GridPoint? point,
    required SchematicPart? part,
    required GridPoint? wireSegA,
    required GridPoint? wireSegB,
    required double gx,
    required double gy,
  })?
  onMultimeterTap;
  final ValueChanged<ProbeAnchor?>? onProbeAnchorTap;
  final void Function(ActiveProbeSlot slot, ProbeAnchor anchor)?
  onProbeAnchorDragged;
  final VoidCallback? onOpenMultimeter;
  final String? multimeterDisabledReason;

  @override
  State<SchematicCanvas> createState() => _SchematicCanvasState();
}

class _SchematicCanvasState extends State<SchematicCanvas> {
  static const EdgeInsets _fitPadding = EdgeInsets.fromLTRB(16, 20, 16, 16);
  static const double _maxFitScale = 1.6;
  static const double _touchPointPartRadiusPx = 24.0;
  static const double _touchWireRadiusPx = 20.0;
  static const double _mousePointPartRadiusPx = 12.0;
  static const double _mouseWireRadiusPx = 8.0;

  final TransformationController _transformController =
      TransformationController();
  final GlobalKey _viewportKey = GlobalKey();
  GridPoint? _hoverPoint;
  GridPoint? _draftStart;

  Size? _lastViewportSize;
  Object? _lastFitKey;
  bool _needsFit = true;
  bool _fitScheduled = false;
  Size? _pendingViewportSize;
  Rect? _pendingContentBounds;
  Rect? _latestContentBounds;
  bool _applyingProgrammaticTransform = false;

  PointerDeviceKind _lastPointerKind = PointerDeviceKind.mouse;
  _ProbeState? _probe;
  Timer? _probeHideTimer;
  WireCurrents? _cachedWireCurrents;
  ComplexWireCurrents? _cachedComplexWireCurrents;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_handleTransformChanged);
    _recomputeWireCurrents();
  }

  @override
  void didUpdateWidget(covariant SchematicCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeTool != widget.activeTool ||
        oldWidget.editMode != widget.editMode) {
      _draftStart = null;
      _clearProbe();
    }
    if (oldWidget.schematic != widget.schematic ||
        oldWidget.conversion != widget.conversion ||
        oldWidget.solution != widget.solution ||
        oldWidget.acSolution != widget.acSolution ||
        oldWidget.enableProbe != widget.enableProbe ||
        oldWidget.multimeterActive != widget.multimeterActive) {
      _clearProbe();
      _recomputeWireCurrents();
    }
    if (oldWidget.fitKey != widget.fitKey) {
      _needsFit = true;
    }
  }

  @override
  void dispose() {
    _probeHideTimer?.cancel();
    _transformController.removeListener(_handleTransformChanged);
    _transformController.dispose();
    super.dispose();
  }

  void _recomputeWireCurrents() {
    final conv = widget.conversion;
    final sol = widget.solution;
    final acSol = widget.acSolution;
    if (conv == null || sol == null) {
      _cachedWireCurrents = null;
    } else {
      _cachedWireCurrents = WireCurrents.compute(
        schematic: widget.schematic,
        conversion: conv,
        solution: sol,
      );
    }
    if (conv == null || acSol == null) {
      _cachedComplexWireCurrents = null;
    } else {
      _cachedComplexWireCurrents = computeComplexWireCurrents(
        schematic: widget.schematic,
        conversion: conv,
        solution: acSol,
      );
    }
  }

  void _handleTransformChanged() {
    if (_applyingProgrammaticTransform) return;
    if (_probe != null) {
      _clearProbe();
    }
  }

  void _clearProbe({bool rebuild = true}) {
    _probeHideTimer?.cancel();
    _probeHideTimer = null;
    if (_probe == null) return;
    if (rebuild && mounted) {
      setState(() => _probe = null);
    } else {
      _probe = null;
    }
  }

  double get _currentScale {
    final m = _transformController.value;
    final sx = math.sqrt(
      m.entry(0, 0) * m.entry(0, 0) + m.entry(1, 0) * m.entry(1, 0),
    );
    return sx > 1e-6 ? sx : 1.0;
  }

  bool _isMouseLike(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.mouse || kind == PointerDeviceKind.trackpad;

  EdgeInsets get _effectiveFitPadding => _fitPadding + widget.obscuredInsets;

  double _computeFitScale(Size viewportSize, Rect contentBounds) {
    final padding = _effectiveFitPadding;
    final availW = math.max(1.0, viewportSize.width - padding.horizontal);
    final availH = math.max(1.0, viewportSize.height - padding.vertical);
    final contentW = math.max(1.0, contentBounds.width);
    final contentH = math.max(1.0, contentBounds.height);
    return math.min(
      _maxFitScale,
      math.min(availW / contentW, availH / contentH),
    );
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

  void _setTransformProgrammatic(Matrix4 matrix) {
    _applyingProgrammaticTransform = true;
    try {
      _transformController.value = matrix;
    } finally {
      _applyingProgrammaticTransform = false;
    }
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
      _setTransformProgrammatic(_computeFitTransform(size, bounds));
    });
  }

  void _resetZoom() {
    _clearProbe();
    final size = _lastViewportSize;
    final bounds = _latestContentBounds;
    if (size == null || bounds == null) {
      _setTransformProgrammatic(Matrix4.identity());
      return;
    }
    _setTransformProgrammatic(_computeFitTransform(size, bounds));
  }

  /// Zoom-independent hit test with priority: connection point > part > wire,
  /// breaking ties by nearest distance in canvas space.
  _HitResult? _hitTest(
    Offset canvasPos,
    GridGeometry geometry, {
    required PointerDeviceKind kind,
    bool includePoints = true,
  }) {
    final scale = _currentScale;
    final isMouse = _isMouseLike(kind);
    final pointPartRadius =
        (isMouse ? _mousePointPartRadiusPx : _touchPointPartRadiusPx) / scale;
    final wireRadius =
        (isMouse ? _mouseWireRadiusPx : _touchWireRadiusPx) / scale;

    // 1. Connection points (part pins & wire vertices).
    if (includePoints) {
      GridPoint? bestPoint;
      var bestPtDist = double.infinity;
      void checkPoint(GridPoint pt) {
        final d = (canvasPos - geometry.toOffset(pt)).distance;
        if (d <= pointPartRadius && d < bestPtDist) {
          bestPtDist = d;
          bestPoint = pt;
        }
      }

      for (final part in widget.schematic.parts) {
        for (final pin in part.pins) {
          checkPoint(pin);
        }
      }
      for (final wire in widget.schematic.wires) {
        for (final pt in wire) {
          checkPoint(pt);
        }
      }
      if (bestPoint != null) {
        return _HitResult.point(bestPoint, bestPtDist);
      }
    }

    // 2. Parts.
    SchematicPart? bestPart;
    var bestPartDist = double.infinity;
    for (final part in widget.schematic.parts) {
      final double d;
      if (part.type == PartType.gnd) {
        final p = geometry.toOffset(part.pins[0]) + const Offset(0, 10);
        d = (canvasPos - p).distance;
      } else if (part.type == PartType.opamp) {
        final g = SchematicPainter.opampGeometry(part, geometry);
        if (g == null) {
          d = part.pins
              .map((pin) => (canvasPos - geometry.toOffset(pin)).distance)
              .reduce(math.min);
        } else {
          d = _distanceToTriangle(canvasPos, g.baseA, g.baseB, g.tip);
        }
      } else {
        final a = geometry.toOffset(part.pins[0]);
        final b = geometry.toOffset(part.pins[1]);
        d = distanceToSegment(canvasPos, a, b);
      }
      if (d <= pointPartRadius && d < bestPartDist) {
        bestPartDist = d;
        bestPart = part;
      }
    }
    if (bestPart != null) {
      return _HitResult.part(bestPart, bestPartDist);
    }

    // 3. Wire segments.
    int? bestWireIdx;
    GridPoint? bestSegA;
    GridPoint? bestSegB;
    var bestWireDist = double.infinity;
    for (var i = 0; i < widget.schematic.wires.length; i++) {
      final wire = widget.schematic.wires[i];
      for (var j = 0; j < wire.length - 1; j++) {
        final a = geometry.toOffset(wire[j]);
        final b = geometry.toOffset(wire[j + 1]);
        final d = distanceToSegment(canvasPos, a, b);
        if (d <= wireRadius && d < bestWireDist) {
          bestWireDist = d;
          bestWireIdx = i;
          bestSegA = wire[j];
          bestSegB = wire[j + 1];
        }
      }
    }
    if (bestWireIdx != null && bestSegA != null && bestSegB != null) {
      return _HitResult.wire(bestWireIdx, bestSegA, bestSegB, bestWireDist);
    }

    return null;
  }

  bool get _canProbe =>
      !widget.multimeterActive &&
      widget.enableProbe &&
      widget.activeTool == EditorTool.select &&
      (widget.solution != null || widget.acSolution != null);

  Complex? _branchAcVoltageForPart(
    SchematicPart part,
    Map<GridPoint, String>? nodeMap,
    AcSolution acSol,
  ) {
    if (part.type == PartType.gnd || nodeMap == null) return null;
    if (part.type == PartType.opamp) {
      final nodeOut = nodeMap[part.pins[2]];
      return nodeOut != null ? acSol.nodeVoltages[nodeOut] : null;
    }
    if (part.pins.length < 2) return null;
    final nA = nodeMap[part.pins[0]];
    final nB = nodeMap[part.pins[1]];
    if (nA == null || nB == null) return null;
    final va = acSol.nodeVoltages[nA];
    final vb = acSol.nodeVoltages[nB];
    if (va == null || vb == null) return null;
    return va - vb;
  }

  void _updateProbeAt(
    Offset canvasPos,
    GridGeometry geometry, {
    required PointerDeviceKind kind,
  }) {
    if (!_canProbe) {
      _clearProbe();
      return;
    }

    final hit = _hitTest(canvasPos, geometry, kind: kind, includePoints: true);
    if (hit == null) {
      _clearProbe();
      return;
    }

    final viewportPos = MatrixUtils.transformPoint(
      _transformController.value,
      canvasPos,
    );
    final nodeMap = widget.nodeOfPoint;
    final acSol = widget.acSolution;
    final sol = widget.solution;

    _ProbeState? next;
    switch (hit.kind) {
      case _HitKind.point:
        if (widget.showNodeBadges) {
          _clearProbe();
          return;
        }
        final pt = hit.point!;
        final node = nodeMap?[pt];
        if (node == null) {
          _clearProbe();
          return;
        }
        if (acSol != null) {
          final v = acSol.nodeVoltages[node];
          if (v == null) {
            _clearProbe();
            return;
          }
          next = _ProbeState(
            viewportPos: viewportPos,
            nodePoint: pt,
            nodeName: node,
            acNodeVoltage: v,
          );
        } else if (sol != null) {
          final voltage = sol.nodeVoltages[node];
          if (voltage == null) {
            _clearProbe();
            return;
          }
          next = _ProbeState(
            viewportPos: viewportPos,
            nodePoint: pt,
            nodeName: node,
            nodeVoltage: voltage,
          );
        } else {
          _clearProbe();
          return;
        }

      case _HitKind.part:
        final part = hit.part!;
        if (part.type == PartType.gnd) {
          if (widget.showNodeBadges) {
            _clearProbe();
            return;
          }
          final pt = part.pins[0];
          final node = nodeMap?[pt];
          if (node == null) {
            _clearProbe();
            return;
          }
          if (acSol != null) {
            final v = acSol.nodeVoltages[node];
            if (v == null) {
              _clearProbe();
              return;
            }
            next = _ProbeState(
              viewportPos: viewportPos,
              nodePoint: pt,
              nodeName: node,
              acNodeVoltage: v,
            );
          } else if (sol != null) {
            final voltage = sol.nodeVoltages[node];
            if (voltage == null) {
              _clearProbe();
              return;
            }
            next = _ProbeState(
              viewportPos: viewportPos,
              nodePoint: pt,
              nodeName: node,
              nodeVoltage: voltage,
            );
          } else {
            _clearProbe();
            return;
          }
          break;
        }

        if (acSol != null) {
          final cur = acSol.elementCurrents[part.id];
          final pwr = acSol.elementPowers[part.id];
          final v = _branchAcVoltageForPart(part, nodeMap, acSol);
          if (cur == null && pwr == null && v == null) {
            _clearProbe();
            return;
          }
          next = _ProbeState(
            viewportPos: viewportPos,
            part: part,
            acPartVoltage: v,
            acPartCurrent: cur,
            acPartPower: pwr,
          );
        } else if (sol != null) {
          final current = sol.elementCurrents[part.id];
          final power = sol.elementPowers[part.id];
          final partVoltage = branchVoltageForPart(part, nodeMap, sol);
          if (current == null && power == null && partVoltage == null) {
            _clearProbe();
            return;
          }
          next = _ProbeState(
            viewportPos: viewportPos,
            part: part,
            partVoltage: partVoltage,
            partCurrent: current,
            partPower: power,
          );
        } else {
          _clearProbe();
          return;
        }

      case _HitKind.wire:
        final segA = hit.wireSegA!;
        final segB = hit.wireSegB!;
        final gx =
            geometry.minX +
            (canvasPos.dx - geometry.origin.dx) / geometry.cellSize;
        final gy =
            geometry.minY +
            (canvasPos.dy - geometry.origin.dy) / geometry.cellSize;
        if (acSol != null) {
          final acWc = _cachedComplexWireCurrents?.currentAtPointOnSegment(
            segA,
            segB,
            gx,
            gy,
          );
          final node = nodeMap?[segA] ?? nodeMap?[segB];
          final acV = node != null ? acSol.nodeVoltages[node] : null;
          next = _ProbeState(
            viewportPos: viewportPos,
            nodeName: node,
            acNodeVoltage: acV,
            isWire: true,
            acWireCurrent: acWc,
          );
        } else {
          final wireCurrent = _cachedWireCurrents?.currentAtPointOnSegment(
            segA,
            segB,
            gx,
            gy,
          );
          next = _ProbeState(
            viewportPos: viewportPos,
            isWire: true,
            wireCurrent: wireCurrent,
          );
        }
    }

    _probeHideTimer?.cancel();
    setState(() => _probe = next);
  }

  void _handleTap(TapUpDetails details, GridGeometry geometry) {
    _clearProbe();
    final pos = details.localPosition;
    final snapped = geometry.snapToGrid(pos);
    final kind = details.kind;

    if (widget.multimeterActive) {
      if (widget.isVoltageOrTheveninMeterMode &&
          widget.onProbeAnchorTap != null) {
        final scale = _currentScale;
        final isMouse = _isMouseLike(kind);
        final pinR = (isMouse ? 10.0 : 14.0) / scale;
        final wireR = (isMouse ? 12.0 : 22.0) / scale;
        final anchor = findNearestProbeAnchor(
          schematic: widget.schematic,
          conversion: widget.conversion,
          geometry: geometry,
          scenePos: pos,
          pinRadiusScene: pinR,
          wireRadiusScene: wireR,
        );
        widget.onProbeAnchorTap!(anchor);
        return;
      }
      final hit = _hitTest(pos, geometry, kind: kind, includePoints: true);
      final (gx, gy) = geometry.toGridDouble(pos);
      widget.onMultimeterTap?.call(
        point: hit?.point,
        part: hit?.part,
        wireSegA: hit?.wireSegA,
        wireSegB: hit?.wireSegB,
        gx: gx,
        gy: gy,
      );
      return;
    }

    if (!widget.editMode || widget.activeTool == EditorTool.select) {
      // Allow tapping parts & wires cleanly (exclude points only when a part
      // or wire is strictly needed; select mode respects priority when a node
      // is known).
      final hit = _hitTest(pos, geometry, kind: kind, includePoints: true);
      if (hit == null) {
        widget.onPartSelected?.call(null);
        return;
      }
      switch (hit.kind) {
        case _HitKind.point:
          final node = widget.nodeOfPoint?[hit.point!];
          if (node != null) {
            widget.onNodeSelected?.call(node);
            return;
          }
          final fallback = _hitTest(
            pos,
            geometry,
            kind: kind,
            includePoints: false,
          );
          if (fallback?.part != null) {
            widget.onPartSelected?.call(fallback!.part!.id);
          } else if (fallback?.wireIndex != null) {
            widget.onWireSelected?.call(fallback!.wireIndex!);
          } else {
            widget.onPartSelected?.call(null);
          }
        case _HitKind.part:
          widget.onPartSelected?.call(hit.part!.id);
        case _HitKind.wire:
          final wireIdx = hit.wireIndex!;
          if (widget.nodeOfPoint != null) {
            final pt = widget.schematic.wires[wireIdx].first;
            final node = widget.nodeOfPoint![pt];
            if (node != null) {
              widget.onNodeSelected?.call(node);
            }
          }
          widget.onWireSelected?.call(wireIdx);
      }
      return;
    }

    if (widget.activeTool == EditorTool.delete) {
      final hit = _hitTest(pos, geometry, kind: kind, includePoints: false);
      widget.onDeleteAt?.call(pos, snapped, hit?.part, hit?.wireIndex);
      return;
    }

    if (widget.activeTool == EditorTool.ground ||
        widget.activeTool == EditorTool.opamp) {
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
    if (partType != null &&
        partType != PartType.gnd &&
        partType != PartType.opamp) {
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

  Widget _buildProbeOverlay(Size viewportSize) {
    final probe = _probe;
    if (probe == null || !_canProbe) return const SizedBox.shrink();

    final tokens = AppTokens.of(context);
    final groundName = widget.conversion?.netlist.ground ?? '0';

    Widget content;
    if (!probe.isWire &&
        probe.nodeName != null &&
        (probe.acNodeVoltage != null || probe.nodeVoltage != null)) {
      final isGround = probe.nodeName == groundName;
      final vText = probe.acNodeVoltage != null
          ? formatAcPhasorPolar(probe.acNodeVoltage!, 'V')
          : formatVoltage(probe.nodeVoltage!);
      content = Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isGround ? 'GND (${probe.nodeName})' : 'N${probe.nodeName}',
              style: engineeringTextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: tokens.primary,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              vText,
              style: engineeringTextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: tokens.emphasis,
              ),
            ),
          ],
        ),
      );
    } else if (probe.part != null) {
      final part = probe.part!;
      final (boxBg, boxFg) = tokens.partIconBoxColors(part.type);
      final acPower = probe.acPartPower;
      final power = probe.partPower != null
          ? cleanZero(probe.partPower!)
          : null;
      String? statusLabel;
      Color statusColor = tokens.inkMuted;
      if (acPower != null) {
        final cls = classifyAcPower(acPower);
        statusLabel = cls.label;
        statusColor = cls.isNeutral
            ? tokens.inkMuted
            : (cls.isSource ? tokens.success : tokens.warning);
      } else if (power != null) {
        if (power.abs() < 1e-12) {
          statusLabel = 'خنثی';
          statusColor = tokens.inkMuted;
        } else if (power > 0) {
          statusLabel = 'مصرف‌کننده';
          statusColor = tokens.warning;
        } else {
          statusLabel = 'تولیدکننده';
          statusColor = tokens.success;
        }
      }

      content = Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: boxBg,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    part.type.jsonName.substring(0, 1),
                    style: engineeringTextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: boxFg,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    part.id,
                    style: engineeringTextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tokens.emphasis,
                    ),
                  ),
                ),
                if (statusLabel != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),
            if (probe.acPartVoltage != null)
              _ProbeMetricRow(
                label: part.type == PartType.opamp ? 'V_out' : 'ولتاژ',
                value: formatAcPhasorPolar(probe.acPartVoltage!, 'V'),
              )
            else if (probe.partVoltage != null)
              _ProbeMetricRow(
                label: part.type == PartType.opamp ? 'V_out' : 'ولتاژ',
                value: formatVoltage(probe.partVoltage!),
              ),
            if (probe.acPartCurrent != null)
              _ProbeMetricRow(
                label: part.type == PartType.opamp ? 'I_out' : 'جریان',
                value: formatAcPhasorPolar(probe.acPartCurrent!, 'A'),
              )
            else if (probe.partCurrent != null)
              _ProbeMetricRow(
                label: part.type == PartType.opamp ? 'I_out' : 'جریان',
                value: formatCurrent(probe.partCurrent!),
              ),
            if (acPower != null) ...[
              _ProbeMetricRow(
                label: 'P',
                value: formatEngineering(acPower.re, 'W', significantDigits: 3),
              ),
              _ProbeMetricRow(
                label: 'Q',
                value: formatEngineering(
                  acPower.im,
                  'var',
                  significantDigits: 3,
                ),
              ),
            ] else if (power != null)
              _ProbeMetricRow(
                label: part.type == PartType.opamp ? 'P' : 'توان',
                value: formatPower(power),
              ),
          ],
        ),
      );
    } else if (probe.isWire) {
      if (widget.acSolution != null) {
        final acWc = probe.acWireCurrent;
        content = Directionality(
          textDirection: TextDirection.rtl,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (probe.nodeName != null && probe.acNodeVoltage != null)
                _ProbeMetricRow(
                  label: probe.nodeName == groundName
                      ? 'GND (${probe.nodeName})'
                      : 'N${probe.nodeName}',
                  value: formatAcPhasorPolar(probe.acNodeVoltage!, 'V'),
                ),
              if (acWc != null)
                _ProbeMetricRow(
                  label: 'جریان سیم',
                  value: acWc.isZero
                      ? '0 A'
                      : formatAcPhasorPolar(acWc.current, 'A'),
                )
              else
                Text(
                  'جریان این قطعه سیم یکتا نیست',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.warning,
                  ),
                ),
            ],
          ),
        );
      } else {
        final wc = probe.wireCurrent;
        content = wc != null
            ? Directionality(
                textDirection: TextDirection.rtl,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.trending_flat_rounded,
                      size: 16,
                      color: tokens.primary,
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'جریان سیم',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        formatCurrent(wc.current),
                        style: engineeringTextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: tokens.emphasis,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : Text(
                'جریان این قطعه سیم یکتا نیست',
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.warning,
                ),
              );
      }
    } else {
      return const SizedBox.shrink();
    }

    // Clamp inside the area not covered by obscuredInsets.
    const cardEstW = 196.0;
    const cardEstH = 92.0;
    const margin = 8.0;
    final minX = widget.obscuredInsets.left + margin;
    final maxX = math.max(
      minX,
      viewportSize.width - widget.obscuredInsets.right - cardEstW - margin,
    );
    final minY = widget.obscuredInsets.top + margin;
    final maxY = math.max(
      minY,
      viewportSize.height - widget.obscuredInsets.bottom - cardEstH - margin,
    );
    final left = (probe.viewportPos.dx + 14).clamp(minX, maxX).toDouble();
    final top = (probe.viewportPos.dy - cardEstH - 10)
        .clamp(minY, maxY)
        .toDouble();

    return Positioned(
      left: left,
      top: top,
      child: IgnorePointer(
        child: Container(
          key: const Key('smart_probe_card'),
          constraints: const BoxConstraints(maxWidth: 230),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(AppRadius.field),
            border: Border.all(color: tokens.outline, width: 1),
            boxShadow: tokens.capsuleShadow,
          ),
          child: content,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    const geometry = GridGeometry.unbounded();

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
      acSolution: widget.acSolution,
      showNodeBadges: widget.showNodeBadges,
      showReferenceArrows: widget.showReferenceArrows,
    );
    _latestContentBounds = contentBounds;

    final activeProbe = _probe;
    final redOffset = widget.multimeterActive
        ? widget.redProbeAnchor?.toOffset(geometry)
        : null;
    final blackOffset = widget.multimeterActive
        ? widget.blackProbeAnchor?.toOffset(geometry)
        : null;

    SchematicPainter buildPainter(Rect? visibleSceneRect, double scale) =>
        SchematicPainter(
          schematic: widget.schematic,
          geometry: geometry,
          colorScheme: colorScheme,
          nodeOfPoint: widget.nodeOfPoint,
          solution: widget.solution,
          acSolution: widget.acSolution,
          complexWireCurrents: _cachedComplexWireCurrents,
          showWireCurrents: widget.showWireCurrents,
          selectedPartId: widget.selectedPartId,
          highlightedPartIds: widget.highlightedPartIds,
          highlightedNodes: widget.highlightedNodes,
          highlightedFromStep: widget.highlightedFromStep,
          stepHighlightColor: tokens.stepHighlight,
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
          nodeBadgeBackgroundColor: tokens.surfaceAlt,
          nodeBadgeForegroundColor: tokens.emphasis,
          draftColor: tokens.accent,
          gridLineColor: tokens.outline,
          gridDotColor: tokens.outlineStrong,
          partValueColor: tokens.inkMuted,
          probeWireFrom:
              activeProbe?.acWireCurrent?.from ?? activeProbe?.wireCurrent?.from,
          probeWireTo:
              activeProbe?.acWireCurrent?.to ?? activeProbe?.wireCurrent?.to,
          probeWireColor: tokens.accent,
          probeNodePoint: activeProbe?.nodePoint,
          redProbePoint: widget.multimeterActive ? widget.redProbePoint : null,
          blackProbePoint: widget.multimeterActive
              ? widget.blackProbePoint
              : null,
          redProbeOffset: redOffset,
          blackProbeOffset: blackOffset,
          meterWireMarkerOffset: widget.multimeterActive
              ? widget.meterWireMarkerOffset
              : null,
          probeRedColor: tokens.probeRed,
          probeBlackColor: tokens.probeBlack,
          probeHaloColor: tokens.probeHalo,
          visibleSceneRect: visibleSceneRect,
          viewportScale: scale,
        );

    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewportSize = Size(
            constraints.maxWidth.isFinite ? constraints.maxWidth : 0,
            constraints.maxHeight.isFinite ? constraints.maxHeight : 0,
          );
          final hasViewport = viewportSize.width > 0 && viewportSize.height > 0;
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

          return Stack(
            key: _viewportKey,
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: tokens.surface,
                  child: ClipRect(
                    child: AnimatedBuilder(
                      animation: _transformController,
                      builder: (context, _) {
                        final matrix = _transformController.value;
                        final scale = _currentScale;
                        final topLeftScene = _transformController.toScene(
                          Offset.zero,
                        );
                        final botRightScene = _transformController.toScene(
                          Offset(viewportSize.width, viewportSize.height),
                        );
                        final visibleRect = Rect.fromPoints(
                          topLeftScene,
                          botRightScene,
                        );
                        return CustomPaint(
                          size: viewportSize,
                          painter: _TransformedScenePainter(
                            matrix: matrix,
                            inner: buildPainter(visibleRect, scale),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Listener(
                  onPointerDown: (event) => _lastPointerKind = event.kind,
                  child: MouseRegion(
                    cursor:
                        widget.editMode &&
                            widget.activeTool != EditorTool.select
                        ? SystemMouseCursors.precise
                        : SystemMouseCursors.grab,
                    onHover: (event) {
                      _lastPointerKind = event.kind;
                      final scenePos = _transformController.toScene(
                        event.localPosition,
                      );
                      if (widget.editMode) {
                        final snapped = geometry.snapToGrid(scenePos);
                        if (snapped != _hoverPoint) {
                          setState(() => _hoverPoint = snapped);
                        }
                      } else if (_canProbe) {
                        _updateProbeAt(scenePos, geometry, kind: event.kind);
                      }
                    },
                    onExit: (_) {
                      if (widget.editMode) {
                        setState(() => _hoverPoint = null);
                      }
                      if (_isMouseLike(_lastPointerKind)) {
                        _clearProbe();
                      }
                    },
                    child: Semantics(
                      label: 'طرحواره مدار',
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTapUp: (details) {
                          final scenePos = _transformController.toScene(
                            details.localPosition,
                          );
                          _handleTap(
                            TapUpDetails(
                              kind: details.kind,
                              globalPosition: details.globalPosition,
                              localPosition: scenePos,
                            ),
                            geometry,
                          );
                        },
                        onLongPressStart: _canProbe
                            ? (details) => _updateProbeAt(
                                _transformController.toScene(
                                  details.localPosition,
                                ),
                                geometry,
                                kind: PointerDeviceKind.touch,
                              )
                            : null,
                        onLongPressMoveUpdate: _canProbe
                            ? (details) => _updateProbeAt(
                                _transformController.toScene(
                                  details.localPosition,
                                ),
                                geometry,
                                kind: PointerDeviceKind.touch,
                              )
                            : null,
                        onLongPressEnd: _canProbe
                            ? (_) {
                                _probeHideTimer?.cancel();
                                _probeHideTimer = Timer(
                                  const Duration(seconds: 2),
                                  () {
                                    if (mounted) {
                                      setState(() => _probe = null);
                                    }
                                  },
                                );
                              }
                            : null,
                        child: InteractiveViewer(
                          transformationController: _transformController,
                          constrained: false,
                          boundaryMargin: const EdgeInsets.all(double.infinity),
                          minScale: math.min(0.05, fitScale * 0.5),
                          maxScale: 3.5,
                          child: SizedBox(
                            width: hasViewport ? viewportSize.width : 1,
                            height: hasViewport ? viewportSize.height : 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.multimeterActive &&
                  widget.isVoltageOrTheveninMeterMode &&
                  widget.onProbeAnchorDragged != null)
                AnimatedBuilder(
                  animation: _transformController,
                  builder: (context, _) {
                    return Stack(
                      children: [
                        if (widget.blackProbeAnchor != null)
                          _buildDraggableProbeHandle(
                            slot: ActiveProbeSlot.black,
                            anchor: widget.blackProbeAnchor!,
                            geometry: geometry,
                            dxSign: -1,
                            semanticLabel: 'جابه‌جایی پراب منفی',
                            key: const Key('probe_drag_black'),
                          ),
                        if (widget.redProbeAnchor != null)
                          _buildDraggableProbeHandle(
                            slot: ActiveProbeSlot.red,
                            anchor: widget.redProbeAnchor!,
                            geometry: geometry,
                            dxSign: 1,
                            semanticLabel: 'جابه‌جایی پراب مثبت',
                            key: const Key('probe_drag_red'),
                          ),
                      ],
                    );
                  },
                ),
              Positioned(
                top: 8,
                right: 8,
                child: Material(
                  color: tokens.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.iconBox),
                  ),
                  elevation: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.surface,
                      borderRadius: BorderRadius.circular(AppRadius.iconBox),
                      boxShadow: tokens.capsuleShadow,
                    ),
                    child: IconButton(
                      tooltip: 'بازنشانی بزرگ‌نمایی',
                      icon: Icon(
                        Icons.fit_screen_rounded,
                        size: 21,
                        color: tokens.emphasis,
                      ),
                      onPressed: _resetZoom,
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        fixedSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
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
              if (hasViewport) _buildProbeOverlay(viewportSize),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDraggableProbeHandle({
    required Key key,
    required ActiveProbeSlot slot,
    required ProbeAnchor anchor,
    required GridGeometry geometry,
    required double dxSign,
    required String semanticLabel,
  }) {
    final tipViewport = MatrixUtils.transformPoint(
      _transformController.value,
      anchor.toOffset(geometry),
    );
    final badgeCenter = tipViewport + Offset(dxSign * 16, -18);
    return Positioned(
      left: badgeCenter.dx - 24,
      top: badgeCenter.dy - 24,
      child: Semantics(
        label: semanticLabel,
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (details) {
            final box =
                _viewportKey.currentContext?.findRenderObject() as RenderBox?;
            final localPos = box != null
                ? box.globalToLocal(details.globalPosition)
                : details.globalPosition;
            final tipScene = _transformController.toScene(localPos);
            final scale = _currentScale;
            final isMouse = _isMouseLike(_lastPointerKind);
            final pinR = (isMouse ? 10.0 : 14.0) / scale;
            final wireR = (isMouse ? 14.0 : 28.0) / scale;
            final candidate = findNearestProbeAnchor(
              schematic: widget.schematic,
              conversion: widget.conversion,
              geometry: geometry,
              scenePos: tipScene,
              pinRadiusScene: pinR,
              wireRadiusScene: wireR,
            );
            if (candidate != null) {
              widget.onProbeAnchorDragged?.call(slot, candidate);
            }
          },
          child: const SizedBox(width: 48, height: 48),
        ),
      ),
    );
  }
}

class _TransformedScenePainter extends CustomPainter {
  _TransformedScenePainter({required this.matrix, required this.inner});

  final Matrix4 matrix;
  final SchematicPainter inner;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.transform(matrix.storage);
    inner.paint(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TransformedScenePainter oldDelegate) {
    return oldDelegate.matrix != matrix ||
        oldDelegate.inner.shouldRepaint(inner);
  }
}

class _ProbeMetricRow extends StatelessWidget {
  const _ProbeMetricRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 1.5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(fontSize: 11, color: tokens.inkMuted),
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              value,
              style: engineeringTextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: tokens.emphasis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

bool _pointInTriangle(Offset p, Offset a, Offset b, Offset c) {
  double sign(Offset p1, Offset p2, Offset p3) =>
      (p1.dx - p3.dx) * (p2.dy - p3.dy) - (p2.dx - p3.dx) * (p1.dy - p3.dy);

  final d1 = sign(p, a, b);
  final d2 = sign(p, b, c);
  final d3 = sign(p, c, a);
  final hasNeg = d1 < 0 || d2 < 0 || d3 < 0;
  final hasPos = d1 > 0 || d2 > 0 || d3 > 0;
  return !(hasNeg && hasPos);
}

double _distanceToTriangle(Offset p, Offset a, Offset b, Offset c) {
  if (_pointInTriangle(p, a, b, c)) {
    return 0.0;
  }
  return math.min(
    distanceToSegment(p, a, b),
    math.min(distanceToSegment(p, b, c), distanceToSegment(p, c, a)),
  );
}
