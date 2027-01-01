import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/equation_formatter.dart';
import '../utils/grid_geometry.dart';
import '../utils/typography.dart';
import '../utils/wire_currents.dart';

/// Placement result for one non-overlapping node voltage label.
class NodeLabelPlacement {
  const NodeLabelPlacement({
    required this.node,
    required this.text,
    required this.anchor,
    required this.rect,
    required this.needsLeader,
    required this.leaderStart,
    required this.leaderEnd,
  });

  final String node;
  final String text;
  final Offset anchor;
  final Rect rect;
  final bool needsLeader;
  final Offset leaderStart;
  final Offset leaderEnd;
}

class SchematicPainter extends CustomPainter {
  SchematicPainter({
    required this.schematic,
    required this.geometry,
    required this.colorScheme,
    this.nodeOfPoint,
    this.solution,
    this.acSolution,
    this.complexWireCurrents,
    this.showWireCurrents = false,
    this.selectedPartId,
    this.highlightedPartIds = const {},
    this.highlightedNodes = const {},
    this.errorIds = const {},
    this.hoverPoint,
    this.draftWirePoints = const [],
    this.draftPinStart,
    this.showNodeBadges = true,
    this.showReferenceArrows = true,
    this.showGrid = true,
    this.editMode = false,
    this.wireColor = const Color(0xFF1E3A5F),
    this.incompleteColor = const Color(0xFFD97706),
    this.incompleteFill = const Color(0xFFFEF3C7),
    this.stepHighlightColor,
    this.highlightedFromStep = false,
    this.probeWireFrom,
    this.probeWireTo,
    this.probeWireColor,
    this.probeNodePoint,
    this.nodeBadgeBackgroundColor,
    this.nodeBadgeForegroundColor,
    this.draftColor,
    this.gridLineColor,
    this.gridDotColor,
    this.partValueColor,
    this.redProbePoint,
    this.blackProbePoint,
    this.redProbeOffset,
    this.blackProbeOffset,
    this.meterWireMarkerOffset,
    this.probeRedColor,
    this.probeBlackColor,
    this.probeHaloColor,
    this.visibleSceneRect,
    this.viewportScale = 1.0,
  });

  final Schematic schematic;
  final GridGeometry geometry;
  final ColorScheme colorScheme;
  final Map<GridPoint, String>? nodeOfPoint;
  final Solution? solution;
  final AcSolution? acSolution;
  final ComplexWireCurrents? complexWireCurrents;
  final bool showWireCurrents;
  final String? selectedPartId;
  final Set<String> highlightedPartIds;
  final Set<String> highlightedNodes;
  final Set<String> errorIds;
  final GridPoint? hoverPoint;
  final List<GridPoint> draftWirePoints;
  final GridPoint? draftPinStart;
  final bool showNodeBadges;
  final bool showReferenceArrows;
  final bool showGrid;
  final bool editMode;
  final Color wireColor;
  final Color incompleteColor;
  final Color incompleteFill;
  final Color? stepHighlightColor;
  final bool highlightedFromStep;
  final GridPoint? probeWireFrom;
  final GridPoint? probeWireTo;
  final Color? probeWireColor;
  final GridPoint? probeNodePoint;
  final Color? nodeBadgeBackgroundColor;
  final Color? nodeBadgeForegroundColor;
  final Color? draftColor;
  final Color? gridLineColor;
  final Color? gridDotColor;
  final Color? partValueColor;
  final GridPoint? redProbePoint;
  final GridPoint? blackProbePoint;
  final Offset? redProbeOffset;
  final Offset? blackProbeOffset;
  final Offset? meterWireMarkerOffset;
  final Color? probeRedColor;
  final Color? probeBlackColor;
  final Color? probeHaloColor;
  final Rect? visibleSceneRect;
  final double viewportScale;

  Color get _activeHighlightColor =>
      highlightedFromStep && stepHighlightColor != null
      ? stepHighlightColor!
      : colorScheme.primary;

  /// Shared op-amp triangle and lead geometry derived purely from stored pin
  /// coordinates. Returns `null` for degenerate layouts where `m == out`.
  static ({
    Offset inpOffset,
    Offset innOffset,
    Offset outOffset,
    Offset baseA,
    Offset baseB,
    Offset tip,
    Offset baseMid,
    Offset inpLeadEnd,
    Offset innLeadEnd,
    Offset plusCenter,
    Offset minusCenter,
    Offset labelCenter,
    Offset unitForward,
    Offset unitPerp,
  })? opampGeometry(SchematicPart part, GridGeometry geometry) {
    if (part.type != PartType.opamp || part.pins.length != 3) {
      return null;
    }
    final pInp = geometry.toOffset(part.pins[0]);
    final pInn = geometry.toOffset(part.pins[1]);
    final pOut = geometry.toOffset(part.pins[2]);
    final m = Offset((pInp.dx + pInn.dx) / 2, (pInp.dy + pInn.dy) / 2);
    final axis = pOut - m;
    final axisLen = axis.distance;
    if (axisLen < 1e-3) {
      return null;
    }
    final u = Offset(axis.dx / axisLen, axis.dy / axisLen);
    final n = Offset(-u.dy, u.dx);

    // Keep the triangle nicely proportioned inside the 2x2 cell span.
    final leadIn = math.min(20.0, axisLen * 0.22);
    final leadOut = math.min(18.0, axisLen * 0.20);
    final triLen = math.max(12.0, axisLen - leadIn - leadOut);
    final baseMid = m + u * leadIn;
    final tip = baseMid + u * triLen;

    // Input pin perpendicular offsets determine triangle height and polarity side.
    final dInp = (pInp.dx - m.dx) * n.dx + (pInp.dy - m.dy) * n.dy;
    final dInn = (pInn.dx - m.dx) * n.dx + (pInn.dy - m.dy) * n.dy;
    final inpSign = dInp >= dInn ? 1.0 : -1.0;
    final innSign = -inpSign;

    final span = math.max((dInp - dInn).abs(), 24.0);
    final halfBase = math.min(math.max(span * 0.62, 26.0), 46.0);
    final baseA = baseMid + n * halfBase;
    final baseB = baseMid - n * halfBase;

    // Lead attachment points along the base edge (aligned with input pins).
    final inpAttachDist = dInp.abs() > 1e-3
        ? dInp.clamp(-halfBase * 0.82, halfBase * 0.82)
        : inpSign * halfBase * 0.5;
    final innAttachDist = dInn.abs() > 1e-3
        ? dInn.clamp(-halfBase * 0.82, halfBase * 0.82)
        : innSign * halfBase * 0.5;
    final inpLeadEnd = baseMid + n * inpAttachDist;
    final innLeadEnd = baseMid + n * innAttachDist;

    // Upright +/- centers inside the triangle near the base edge.
    final signInset = math.min(13.0, triLen * 0.26);
    final plusCenter = baseMid + u * signInset + n * (inpAttachDist * 0.85);
    final minusCenter = baseMid + u * signInset + n * (innAttachDist * 0.85);

    // Label positioned clear of the triangle and leads (above on screen when possible).
    final bodyCenter = Offset((baseMid.dx + tip.dx) / 2, (baseMid.dy + tip.dy) / 2);
    final upSide = n.dy <= 0 ? n : Offset(-n.dx, -n.dy);
    final labelCenter = bodyCenter + upSide * (halfBase + 14.0);

    return (
      inpOffset: pInp,
      innOffset: pInn,
      outOffset: pOut,
      baseA: baseA,
      baseB: baseB,
      tip: tip,
      baseMid: baseMid,
      inpLeadEnd: inpLeadEnd,
      innLeadEnd: innLeadEnd,
      plusCenter: plusCenter,
      minusCenter: minusCenter,
      labelCenter: labelCenter,
      unitForward: u,
      unitPerp: n,
    );
  }

  /// Computes non-overlapping node voltage label placements shared by both
  /// [paint] and [computeContentBounds] so auto-fit always includes labels.
  static List<NodeLabelPlacement> computeNodeLabelPlacements({
    required Schematic schematic,
    required GridGeometry geometry,
    Map<GridPoint, String>? nodeOfPoint,
    Solution? solution,
    AcSolution? acSolution,
    bool showNodeBadges = true,
  }) {
    if (!showNodeBadges || nodeOfPoint == null) return const [];

    final repPoint = _representativeNodePoints(nodeOfPoint);
    if (repPoint.isEmpty) return const [];

    // Build obstacle rectangles for all part bodies and labels.
    final obstacles = <Rect>[];
    for (final part in schematic.parts) {
      if (part.type == PartType.gnd) {
        final p = geometry.toOffset(part.pins[0]);
        obstacles.add(Rect.fromLTRB(p.dx - 16, p.dy - 4, p.dx + 16, p.dy + 26));
        continue;
      }

      if (part.type == PartType.opamp) {
        final g = opampGeometry(part, geometry);
        if (g != null) {
          final minX = math.min(g.baseA.dx, math.min(g.baseB.dx, g.tip.dx));
          final maxX = math.max(g.baseA.dx, math.max(g.baseB.dx, g.tip.dx));
          final minY = math.min(g.baseA.dy, math.min(g.baseB.dy, g.tip.dy));
          final maxY = math.max(g.baseA.dy, math.max(g.baseB.dy, g.tip.dy));
          obstacles.add(Rect.fromLTRB(minX - 6, minY - 6, maxX + 6, maxY + 6));
          obstacles.add(
            Rect.fromCenter(center: g.labelCenter, width: 32, height: 18),
          );
        }
        continue;
      }

      final a = geometry.toOffset(part.pins[0]);
      final b = geometry.toOffset(part.pins[1]);
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final isHorizontal = (a.dy - b.dy).abs() < (a.dx - b.dx).abs();

      obstacles.add(Rect.fromCenter(center: mid, width: 48, height: 48));

      final valueText = _formatLabelValueText(part);
      final maxChars = math.max(part.id.length, valueText.length);
      final estTextWidth = math.max(30.0, maxChars * 6.8 + 8.0);
      if (isHorizontal) {
        obstacles.add(
          Rect.fromLTRB(
            mid.dx - estTextWidth / 2,
            mid.dy - 36,
            mid.dx + estTextWidth / 2,
            mid.dy + 34,
          ),
        );
      } else {
        obstacles.add(
          Rect.fromLTRB(
            mid.dx - 20,
            mid.dy - 20,
            mid.dx + 28 + estTextWidth,
            mid.dy + 20,
          ),
        );
      }
    }

    final placed = <NodeLabelPlacement>[];
    final sortedNodes = repPoint.keys.toList()
      ..sort((a, b) {
        final na = double.tryParse(a);
        final nb = double.tryParse(b);
        if (na != null && nb != null) return na.compareTo(nb);
        return a.compareTo(b);
      });

    for (final node in sortedNodes) {
      final anchor = geometry.toOffset(repPoint[node]!);
      final acVoltage = acSolution?.nodeVoltages[node];
      final voltage = solution?.nodeVoltages[node];
      final text = acVoltage != null
          ? 'N$node: ${formatAcPhasorPolar(acVoltage, 'V')}'
          : (voltage != null ? 'N$node: ${formatVoltage(voltage)}' : 'N$node');
      final estWidth = text.length * 6.8 + 12.0;
      const estHeight = 22.0;
      final hw = estWidth / 2;
      final hh = estHeight / 2;

      final candidates = <Offset>[
        // Near ring: above, right, left, below, diagonals.
        Offset(0, -(hh + 10)),
        Offset(hw + 12, 0),
        Offset(-(hw + 12), 0),
        Offset(0, hh + 14),
        Offset(hw + 8, -(hh + 10)),
        Offset(-(hw + 8), -(hh + 10)),
        Offset(hw + 8, hh + 12),
        Offset(-(hw + 8), hh + 12),
        // Extended ring with leader lines.
        Offset(0, -(hh + 30)),
        Offset(0, hh + 34),
        Offset(hw + 28, -(hh + 22)),
        Offset(-(hw + 28), -(hh + 22)),
        Offset(hw + 28, hh + 24),
        Offset(-(hw + 28), hh + 24),
      ];

      Rect bestRect = Rect.fromCenter(
        center: anchor + candidates.first,
        width: estWidth,
        height: estHeight,
      );
      var bestOverlap = double.infinity;
      var bestIndex = 0;

      for (var i = 0; i < candidates.length; i++) {
        final rect = Rect.fromCenter(
          center: anchor + candidates[i],
          width: estWidth,
          height: estHeight,
        );
        var overlapArea = 0.0;
        for (final obs in obstacles) {
          final inter = rect.intersect(obs);
          if (inter.width > 0 && inter.height > 0) {
            overlapArea += inter.width * inter.height;
          }
        }
        if (overlapArea == 0.0) {
          bestRect = rect;
          bestOverlap = 0.0;
          bestIndex = i;
          break;
        }
        if (overlapArea < bestOverlap) {
          bestOverlap = overlapArea;
          bestRect = rect;
          bestIndex = i;
        }
      }

      final clampedClosest = Offset(
        anchor.dx.clamp(bestRect.left, bestRect.right),
        anchor.dy.clamp(bestRect.top, bestRect.bottom),
      );
      final distToAnchor = (clampedClosest - anchor).distance;
      final needsLeader = bestIndex >= 8 || distToAnchor > 16.0;

      placed.add(
        NodeLabelPlacement(
          node: node,
          text: text,
          anchor: anchor,
          rect: bestRect,
          needsLeader: needsLeader,
          leaderStart: anchor,
          leaderEnd: clampedClosest,
        ),
      );
      obstacles.add(bestRect.inflate(2));
    }

    return placed;
  }

  /// Computes the tight visual bounding box in canvas coordinates covering
  /// all wires, part symbols, part labels, ground drops, and node badges.
  static Rect computeContentBounds({
    required Schematic schematic,
    required GridGeometry geometry,
    Map<GridPoint, String>? nodeOfPoint,
    Solution? solution,
    AcSolution? acSolution,
    bool showNodeBadges = true,
    bool showReferenceArrows = true,
  }) {
    if (schematic.parts.isEmpty && schematic.wires.isEmpty) {
      if (!geometry.clampToBounds) {
        return Rect.fromLTWH(
          geometry.origin.dx,
          geometry.origin.dy,
          geometry.cellSize * 6,
          geometry.cellSize * 4,
        );
      }
      return Offset.zero & geometry.canvasSize;
    }

    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;

    void includeRect(Rect r) {
      if (r.left < minX) minX = r.left;
      if (r.top < minY) minY = r.top;
      if (r.right > maxX) maxX = r.right;
      if (r.bottom > maxY) maxY = r.bottom;
    }

    for (final wire in schematic.wires) {
      for (final pt in wire) {
        final p = geometry.toOffset(pt);
        includeRect(Rect.fromCenter(center: p, width: 10, height: 10));
      }
    }

    for (final part in schematic.parts) {
      if (part.type == PartType.gnd) {
        final p = geometry.toOffset(part.pins[0]);
        includeRect(Rect.fromLTRB(p.dx - 16, p.dy - 4, p.dx + 16, p.dy + 26));
        continue;
      }

      if (part.type == PartType.opamp) {
        for (final pin in part.pins) {
          includeRect(
            Rect.fromCenter(
              center: geometry.toOffset(pin),
              width: 16,
              height: 16,
            ),
          );
        }
        final g = opampGeometry(part, geometry);
        if (g != null) {
          final minX = math.min(g.baseA.dx, math.min(g.baseB.dx, g.tip.dx));
          final maxX = math.max(g.baseA.dx, math.max(g.baseB.dx, g.tip.dx));
          final minY = math.min(g.baseA.dy, math.min(g.baseB.dy, g.tip.dy));
          final maxY = math.max(g.baseA.dy, math.max(g.baseB.dy, g.tip.dy));
          includeRect(Rect.fromLTRB(minX - 8, minY - 8, maxX + 8, maxY + 8));
          includeRect(
            Rect.fromCenter(center: g.labelCenter, width: 36, height: 22),
          );
        }
        continue;
      }

      final a = geometry.toOffset(part.pins[0]);
      final b = geometry.toOffset(part.pins[1]);
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final isHorizontal = (a.dy - b.dy).abs() < (a.dx - b.dx).abs();

      final pinPad = showReferenceArrows ? 28.0 : 12.0;
      includeRect(Rect.fromCenter(center: a, width: pinPad, height: pinPad));
      includeRect(Rect.fromCenter(center: b, width: pinPad, height: pinPad));
      includeRect(Rect.fromCenter(center: mid, width: 48, height: 48));

      final valueText = _formatLabelValueText(part);
      final maxChars = math.max(part.id.length, valueText.length);
      final estTextWidth = math.max(30.0, maxChars * 6.8 + 8.0);

      if (isHorizontal) {
        includeRect(
          Rect.fromLTRB(
            mid.dx - estTextWidth / 2,
            mid.dy - 38,
            mid.dx + estTextWidth / 2,
            mid.dy + 36,
          ),
        );
      } else {
        includeRect(
          Rect.fromLTRB(
            mid.dx - 24,
            mid.dy - 24,
            mid.dx + 28 + estTextWidth,
            mid.dy + 24,
          ),
        );
      }
    }

    final placements = computeNodeLabelPlacements(
      schematic: schematic,
      geometry: geometry,
      nodeOfPoint: nodeOfPoint,
      solution: solution,
      acSolution: acSolution,
      showNodeBadges: showNodeBadges,
    );
    for (final p in placements) {
      includeRect(p.rect);
    }

    if (!minX.isFinite || !minY.isFinite) {
      if (!geometry.clampToBounds) {
        return Rect.fromLTWH(
          0,
          0,
          geometry.cellSize * 6,
          geometry.cellSize * 4,
        );
      }
      return Offset.zero & geometry.canvasSize;
    }

    if (!geometry.clampToBounds) {
      return Rect.fromLTRB(minX - 4, minY - 4, maxX + 4, maxY + 4);
    }

    return Rect.fromLTRB(
      math.max(0.0, minX - 4),
      math.max(0.0, minY - 4),
      math.min(geometry.canvasSize.width, maxX + 4),
      math.min(geometry.canvasSize.height, maxY + 4),
    );
  }

  static Map<String, GridPoint> _representativeNodePoints(
    Map<GridPoint, String> mapping,
  ) {
    final repPoint = <String, GridPoint>{};
    for (final entry in mapping.entries) {
      final node = entry.value;
      if (node == '0') continue;
      final pt = entry.key;
      final prev = repPoint[node];
      if (prev == null || pt.y < prev.y || (pt.y == prev.y && pt.x < prev.x)) {
        repPoint[node] = pt;
      }
    }
    return repPoint;
  }

  static String _formatLabelValueText(SchematicPart part) {
    final base = formatSchematicPartValue(part);
    final ctrl = part.control;
    if (ctrl == null) {
      if (part.type.controlKind != ControlKind.none) {
        return '$base·Ctrl?';
      }
      return base;
    }
    if (ctrl.isCurrent) {
      return '$base·I(${ctrl.current})';
    }
    return '$base·${formatVoltageControlSummary(ctrl.voltage!)}';
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = colorScheme.surface;
    canvas.drawRect(Offset.zero & size, bgPaint);

    if (showGrid) {
      _drawGrid(canvas, size);
    }

    _drawWires(canvas);
    _drawJunctionDots(canvas);

    if (probeWireFrom != null && probeWireTo != null) {
      _drawProbeWireArrow(canvas, probeWireFrom!, probeWireTo!);
    }

    if (probeNodePoint != null) {
      final p = geometry.toOffset(probeNodePoint!);
      final c = probeWireColor ?? colorScheme.primary;
      canvas.drawCircle(p, 9, Paint()..color = c.withValues(alpha: 0.22));
      canvas.drawCircle(
        p,
        5,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    for (final part in schematic.parts) {
      _drawPart(canvas, part);
    }

    if (showNodeBadges && nodeOfPoint != null) {
      _drawNodeBadges(canvas);
    }

    if (showWireCurrents && complexWireCurrents != null) {
      _drawComplexWireCurrents(canvas);
    }

    if (meterWireMarkerOffset != null) {
      final halo = probeHaloColor ?? colorScheme.surface;
      final c = probeWireColor ?? colorScheme.primary;
      canvas.drawCircle(meterWireMarkerOffset!, 8.0, Paint()..color = halo);
      canvas.drawCircle(meterWireMarkerOffset!, 5.0, Paint()..color = c);
    }

    if (redProbeOffset != null ||
        blackProbeOffset != null ||
        redProbePoint != null ||
        blackProbePoint != null) {
      _drawMultimeterProbes(canvas);
    }

    _drawDraftOverlays(canvas);
  }

  void _drawGrid(Canvas canvas, Size size) {
    final minorPaint = Paint()
      ..color = (gridLineColor ?? colorScheme.outlineVariant).withValues(
        alpha: editMode ? 0.55 : 0.25,
      )
      ..strokeWidth = 1.0;

    final dotPaint = Paint()
      ..color = (gridDotColor ?? colorScheme.outline).withValues(
        alpha: editMode ? 0.45 : 0.24,
      );

    final rect = visibleSceneRect;
    if (rect != null && !geometry.clampToBounds) {
      final cs = geometry.cellSize;
      // Thin out grid when zoomed far out so it never becomes a solid sheet.
      var step = 1;
      while (cs * step * viewportScale < 18.0 && step < 1024) {
        step *= 2;
      }
      final startX =
          (((rect.left - geometry.origin.dx) / cs).floor() - 1) ~/ step * step;
      final endX = ((rect.right - geometry.origin.dx) / cs).ceil() + 1;
      final startY =
          (((rect.top - geometry.origin.dy) / cs).floor() - 1) ~/ step * step;
      final endY = ((rect.bottom - geometry.origin.dy) / cs).ceil() + 1;

      if (editMode) {
        for (var x = startX; x <= endX; x += step) {
          final px = geometry.origin.dx + x * cs;
          canvas.drawLine(
            Offset(px, rect.top),
            Offset(px, rect.bottom),
            minorPaint,
          );
        }
        for (var y = startY; y <= endY; y += step) {
          final py = geometry.origin.dy + y * cs;
          canvas.drawLine(
            Offset(rect.left, py),
            Offset(rect.right, py),
            minorPaint,
          );
        }
      }

      final radius = (editMode ? 2.2 : 1.5) / viewportScale.clamp(0.4, 1.5);
      for (var x = startX; x <= endX; x += step) {
        final px = geometry.origin.dx + x * cs;
        for (var y = startY; y <= endY; y += step) {
          final py = geometry.origin.dy + y * cs;
          canvas.drawCircle(Offset(px, py), radius, dotPaint);
        }
      }
      return;
    }

    for (var x = geometry.minX; x <= geometry.maxX; x++) {
      final px = geometry.origin.dx + (x - geometry.minX) * geometry.cellSize;
      if (editMode) {
        canvas.drawLine(
          Offset(px, geometry.origin.dy),
          Offset(px, size.height - geometry.origin.dy),
          minorPaint,
        );
      }
      for (var y = geometry.minY; y <= geometry.maxY; y++) {
        final py = geometry.origin.dy + (y - geometry.minY) * geometry.cellSize;
        canvas.drawCircle(Offset(px, py), editMode ? 2.2 : 1.5, dotPaint);
      }
    }

    if (editMode) {
      for (var y = geometry.minY; y <= geometry.maxY; y++) {
        final py = geometry.origin.dy + (y - geometry.minY) * geometry.cellSize;
        canvas.drawLine(
          Offset(geometry.origin.dx, py),
          Offset(size.width - geometry.origin.dx, py),
          minorPaint,
        );
      }
    }
  }

  void _drawWires(Canvas canvas) {
    final highlightColor = _activeHighlightColor;
    for (final wire in schematic.wires) {
      if (wire.length < 2) continue;
      for (var i = 0; i < wire.length - 1; i++) {
        final p1 = geometry.toOffset(wire[i]);
        final p2 = geometry.toOffset(wire[i + 1]);
        final nodeName = nodeOfPoint?[wire[i]];
        final isHighlighted =
            nodeName != null && highlightedNodes.contains(nodeName);
        final isError = nodeName != null && errorIds.contains(nodeName);

        final color = isError
            ? colorScheme.error
            : isHighlighted
            ? highlightColor
            : wireColor;

        final paint = Paint()
          ..color = color
          ..strokeWidth = (isHighlighted || isError) ? 3.4 : 2.3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawLine(p1, p2, paint);
      }
    }
  }

  void _drawProbeWireArrow(Canvas canvas, GridPoint from, GridPoint to) {
    final p1 = geometry.toOffset(from);
    final p2 = geometry.toOffset(to);
    final diff = p2 - p1;
    final len = diff.distance;
    if (len < 1e-3) return;
    final u = diff / len;
    final mid = Offset((p1.dx + p2.dx) / 2, (p1.dy + p2.dy) / 2);
    final color = probeWireColor ?? colorScheme.primary;

    canvas.drawLine(
      p1,
      p2,
      Paint()
        ..color = color.withValues(alpha: 0.35)
        ..strokeWidth = 7.0
        ..strokeCap = StrokeCap.round,
    );

    final tip = mid + u * math.min(9.0, len * 0.35);
    final perp = Offset(-u.dy, u.dx);
    final arrowPaint = Paint()
      ..color = color
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(tip - u * 8.0 + perp * 5.5, tip, arrowPaint);
    canvas.drawLine(tip - u * 8.0 - perp * 5.5, tip, arrowPaint);
  }

  void _drawJunctionDots(Canvas canvas) {
    final highlightColor = _activeHighlightColor;
    final degree = <GridPoint, int>{};

    for (final wire in schematic.wires) {
      for (var i = 0; i < wire.length; i++) {
        final pt = wire[i];
        var add = 0;
        if (i > 0) add++;
        if (i < wire.length - 1) add++;
        degree[pt] = (degree[pt] ?? 0) + add;
      }
    }
    for (final part in schematic.parts) {
      for (final pin in part.pins) {
        degree[pin] = (degree[pin] ?? 0) + 1;
      }
    }

    for (final pt in degree.keys.toList()) {
      for (final wire in schematic.wires) {
        for (var i = 0; i < wire.length - 1; i++) {
          final a = wire[i];
          final b = wire[i + 1];
          if (pt != a && pt != b && pointOnOrthogonalSegment(pt, a, b)) {
            degree[pt] = (degree[pt] ?? 0) + 2;
          }
        }
      }
    }

    for (final entry in degree.entries) {
      if (entry.value < 3) continue;
      final pt = entry.key;
      final nodeName = nodeOfPoint?[pt];
      final isHighlighted =
          nodeName != null && highlightedNodes.contains(nodeName);
      final isError = nodeName != null && errorIds.contains(nodeName);
      final dotColor = isError
          ? colorScheme.error
          : isHighlighted
          ? highlightColor
          : wireColor;
      canvas.drawCircle(geometry.toOffset(pt), 4.2, Paint()..color = dotColor);
    }
  }

  void _drawPart(Canvas canvas, SchematicPart part) {
    final isSelected = part.id == selectedPartId;
    final isHighlighted = highlightedPartIds.contains(part.id);
    final isError = errorIds.contains(part.id);
    final isMissingValue = part.isMissingValue;
    final isMissingControl =
        part.type.controlKind != ControlKind.none && part.control == null;
    final isIncomplete = isMissingValue || isMissingControl;

    final highlightColor = _activeHighlightColor;
    final accent = isError
        ? colorScheme.error
        : isIncomplete
        ? incompleteColor
        : (isSelected || isHighlighted)
        ? highlightColor
        : wireColor;

    if (part.type == PartType.gnd) {
      _drawGround(canvas, geometry.toOffset(part.pins[0]), accent, isSelected);
      return;
    }

    if (part.type == PartType.opamp) {
      _drawOpamp(
        canvas,
        part,
        accent: accent,
        isSelected: isSelected,
        isHighlighted: isHighlighted,
        isError: isError,
      );
      return;
    }

    final a = geometry.toOffset(part.pins[0]);
    final b = geometry.toOffset(part.pins[1]);
    final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    final diff = b - a;
    final dist = diff.distance;
    if (dist < 1e-3) return;
    final angle = math.atan2(diff.dy, diff.dx);

    final strokeWidth = (isSelected || isHighlighted || isError || isIncomplete)
        ? 2.8
        : 2.1;
    final bodyPaint = Paint()
      ..color = accent
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillColor = isError
        ? colorScheme.errorContainer.withValues(alpha: 0.45)
        : isIncomplete
        ? incompleteFill
        : (isSelected || isHighlighted)
        ? highlightColor.withValues(alpha: 0.16)
        : colorScheme.surface;

    final halfBody = math.min(24.0, dist * 0.36);
    final halfSymbol = switch (part.type) {
      PartType.r => halfBody,
      PartType.c => 6.0,
      PartType.l => halfBody,
      PartType.v || PartType.i => 20.0,
      PartType.vcvs || PartType.ccvs || PartType.vccs || PartType.cccs => 22.0,
      PartType.gnd || PartType.opamp => 0.0,
    };

    canvas.save();
    canvas.translate(mid.dx, mid.dy);
    canvas.rotate(angle);

    if (isSelected || isHighlighted || isError || isIncomplete) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: dist + 8, height: 44),
          const Radius.circular(10),
        ),
        Paint()..color = accent.withValues(alpha: 0.12),
      );
    }

    canvas.drawLine(Offset(-dist / 2, 0), Offset(-halfSymbol, 0), bodyPaint);
    canvas.drawLine(Offset(halfSymbol, 0), Offset(dist / 2, 0), bodyPaint);

    switch (part.type) {
      case PartType.r:
        _drawResistorBody(canvas, halfBody, bodyPaint);
      case PartType.c:
        _drawCapacitorBody(canvas, halfSymbol, bodyPaint);
      case PartType.l:
        _drawInductorBody(canvas, halfBody, bodyPaint);
      case PartType.v:
        _drawCircleSource(
          canvas,
          20.0,
          fillColor,
          bodyPaint,
          angle: angle,
          isVoltage: true,
          isAc: part.ac != null,
        );
      case PartType.i:
        _drawCircleSource(
          canvas,
          20.0,
          fillColor,
          bodyPaint,
          angle: angle,
          isVoltage: false,
          isAc: part.ac != null,
        );
      case PartType.vcvs:
      case PartType.ccvs:
        _drawDiamondSource(
          canvas,
          22.0,
          fillColor,
          bodyPaint,
          angle: angle,
          isVoltage: true,
        );
      case PartType.vccs:
      case PartType.cccs:
        _drawDiamondSource(
          canvas,
          22.0,
          fillColor,
          bodyPaint,
          angle: angle,
          isVoltage: false,
        );
      case PartType.gnd:
      case PartType.opamp:
        break;
    }

    if (showReferenceArrows) {
      _drawReferenceArrow(
        canvas,
        halfSymbol: halfSymbol,
        halfDist: dist / 2,
        accent: accent,
        emphasize: isSelected || isHighlighted,
      );
    }

    canvas.restore();

    if (editMode || isSelected) {
      final pinPaint = Paint()..color = accent;
      canvas.drawCircle(a, 3.5, pinPaint);
      canvas.drawCircle(b, 3.5, pinPaint);
    }

    if (showReferenceArrows) {
      _drawPinPolarityBadges(canvas, a, b, accent);
    }

    _drawPartLabel(canvas, part, a, b, mid, accent);
  }

  void _drawOpamp(
    Canvas canvas,
    SchematicPart part, {
    required Color accent,
    required bool isSelected,
    required bool isHighlighted,
    required bool isError,
  }) {
    final g = opampGeometry(part, geometry);
    final strokeWidth = (isSelected || isHighlighted || isError) ? 2.8 : 2.1;
    final bodyPaint = Paint()
      ..color = accent
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillColor = isError
        ? colorScheme.errorContainer.withValues(alpha: 0.45)
        : (isSelected || isHighlighted)
        ? _activeHighlightColor.withValues(alpha: 0.16)
        : colorScheme.surface;

    if (g == null) {
      // Degenerate JSON layout: draw pin dots and label without crashing.
      final pinPaint = Paint()..color = accent;
      for (final pin in part.pins) {
        canvas.drawCircle(geometry.toOffset(pin), 3.8, pinPaint);
      }
      final fallbackPos =
          geometry.toOffset(part.pins[2]) + const Offset(0, -18);
      final tp = TextPainter(
        text: TextSpan(
          text: part.id,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: accent,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, fallbackPos - Offset(tp.width / 2, tp.height / 2));
      return;
    }

    final triangle = Path()
      ..moveTo(g.baseA.dx, g.baseA.dy)
      ..lineTo(g.baseB.dx, g.baseB.dy)
      ..lineTo(g.tip.dx, g.tip.dy)
      ..close();

    if (isSelected || isHighlighted || isError) {
      canvas.drawPath(
        triangle,
        Paint()
          ..color = accent.withValues(alpha: 0.14)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9.0
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Leads connecting stored pins to the triangle body.
    canvas.drawLine(g.inpOffset, g.inpLeadEnd, bodyPaint);
    canvas.drawLine(g.innOffset, g.innLeadEnd, bodyPaint);
    canvas.drawLine(g.tip, g.outOffset, bodyPaint);

    // Triangle fill and outline.
    canvas.drawPath(triangle, Paint()..color = fillColor);
    canvas.drawPath(triangle, bodyPaint);

    // Upright '+' and '−' signs drawn in unrotated canvas coordinates.
    final signPaint = Paint()
      ..color = accent
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round;
    const arm = 4.2;
    // '+' at inp side
    canvas.drawLine(
      Offset(g.plusCenter.dx - arm, g.plusCenter.dy),
      Offset(g.plusCenter.dx + arm, g.plusCenter.dy),
      signPaint,
    );
    canvas.drawLine(
      Offset(g.plusCenter.dx, g.plusCenter.dy - arm),
      Offset(g.plusCenter.dx, g.plusCenter.dy + arm),
      signPaint,
    );
    // '−' at inn side
    canvas.drawLine(
      Offset(g.minusCenter.dx - arm, g.minusCenter.dy),
      Offset(g.minusCenter.dx + arm, g.minusCenter.dy),
      signPaint,
    );

    if (editMode || isSelected) {
      final pinPaint = Paint()..color = accent;
      canvas.drawCircle(g.inpOffset, 3.5, pinPaint);
      canvas.drawCircle(g.innOffset, 3.5, pinPaint);
      canvas.drawCircle(g.outOffset, 3.5, pinPaint);
    }

    // ID label positioned clear of leads.
    final tp = TextPainter(
      text: TextSpan(
        text: part.id,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: accent,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, g.labelCenter - Offset(tp.width / 2, tp.height / 2));
  }

  void _drawResistorBody(Canvas canvas, double halfBody, Paint paint) {
    final path = Path()..moveTo(-halfBody, 0);
    const segments = 6;
    const amp = 9.0;
    final step = (halfBody * 2) / segments;
    for (var i = 0; i < segments; i++) {
      final x = -halfBody + step * (i + 0.5);
      final y = (i.isEven ? -amp : amp);
      path.lineTo(x, y);
    }
    path.lineTo(halfBody, 0);
    canvas.drawPath(path, paint);
  }

  void _drawReferenceArrow(
    Canvas canvas, {
    required double halfSymbol,
    required double halfDist,
    required Color accent,
    required bool emphasize,
  }) {
    final leadLen = halfDist - halfSymbol;
    final chevronPaint = Paint()
      ..color = accent.withValues(alpha: emphasize ? 0.95 : 0.72)
      ..strokeWidth = emphasize ? 2.0 : 1.55
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const wingX = 4.5;
    const wingY = 3.6;

    final Offset tip;
    if (leadLen >= 10) {
      tip = Offset(halfSymbol + leadLen * 0.58, 0);
    } else {
      tip = Offset(math.min(halfDist - 2, 10), -13);
      canvas.drawLine(tip - const Offset(10, 0), tip, chevronPaint);
    }
    canvas.drawLine(tip + const Offset(-wingX, -wingY), tip, chevronPaint);
    canvas.drawLine(tip + const Offset(-wingX, wingY), tip, chevronPaint);
  }

  void _drawPinPolarityBadges(Canvas canvas, Offset a, Offset b, Color accent) {
    final diff = b - a;
    final dist = diff.distance;
    if (dist < 1e-3) return;
    final u = diff / dist;
    final isHorizontal = diff.dy.abs() < diff.dx.abs();
    final side = isHorizontal ? const Offset(0, 11) : const Offset(-11, 0);
    final inset = math.min(8.0, dist * 0.14);
    final signPaint = Paint()
      ..color = accent.withValues(alpha: 0.9)
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round;
    const s = 3.4;
    final pa = a + u * inset + side;
    final pb = b - u * inset + side;
    canvas.drawLine(
      pa + const Offset(-s, 0),
      pa + const Offset(s, 0),
      signPaint,
    );
    canvas.drawLine(
      pa + const Offset(0, -s),
      pa + const Offset(0, s),
      signPaint,
    );
    canvas.drawLine(
      pb + const Offset(-s, 0),
      pb + const Offset(s, 0),
      signPaint,
    );
  }

  void _drawCapacitorBody(Canvas canvas, double halfGap, Paint paint) {
    const halfPlate = 12.0;
    canvas.drawLine(
      Offset(-halfGap, -halfPlate),
      Offset(-halfGap, halfPlate),
      paint,
    );
    canvas.drawLine(
      Offset(halfGap, -halfPlate),
      Offset(halfGap, halfPlate),
      paint,
    );
  }

  void _drawInductorBody(Canvas canvas, double halfBody, Paint paint) {
    const coils = 4;
    final diameter = (halfBody * 2) / coils;
    final r = diameter / 2;
    final path = Path();
    for (var i = 0; i < coils; i++) {
      final left = -halfBody + i * diameter;
      final rect = Rect.fromLTWH(left, -r, diameter, diameter);
      if (i == 0) {
        path.moveTo(left, 0);
      }
      path.arcTo(rect, math.pi, math.pi, false);
    }
    canvas.drawPath(path, paint);
  }

  void _drawSineWave(Canvas canvas, Offset center, double halfWidth, double amp, Paint paint) {
    final path = Path();
    const steps = 16;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = center.dx - halfWidth + t * halfWidth * 2;
      final y = center.dy - math.sin(t * 2 * math.pi) * amp;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  void _drawCircleSource(
    Canvas canvas,
    double radius,
    Color fillColor,
    Paint paint, {
    required double angle,
    required bool isVoltage,
    bool isAc = false,
  }) {
    canvas.drawCircle(Offset.zero, radius, Paint()..color = fillColor);
    canvas.drawCircle(Offset.zero, radius, paint);
    if (isVoltage) {
      if (isAc) {
        // Upright '+' and '−' near pin ends + centered upright sine wave.
        final signPaint = Paint()
          ..color = paint.color
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        // Centered upright sine wave.
        canvas.save();
        canvas.rotate(-angle);
        _drawSineWave(canvas, Offset.zero, 6.2, 3.6, signPaint);
        canvas.restore();
        // '+' toward pin a (-x) and '−' toward pin b (+x), drawn upright.
        const arm = 2.6;
        final plusPos = Offset(-radius * 0.56, 0);
        final minusPos = Offset(radius * 0.56, 0);
        canvas.save();
        canvas.translate(plusPos.dx, plusPos.dy);
        canvas.rotate(-angle);
        canvas.drawLine(const Offset(-arm, 0), const Offset(arm, 0), signPaint);
        canvas.drawLine(const Offset(0, -arm), const Offset(0, arm), signPaint);
        canvas.restore();
        canvas.save();
        canvas.translate(minusPos.dx, minusPos.dy);
        canvas.rotate(-angle);
        canvas.drawLine(const Offset(-arm, 0), const Offset(arm, 0), signPaint);
        canvas.restore();
      } else {
        _drawPlusMinus(canvas, radius * 0.48, angle, paint);
      }
    } else if (isAc) {
      // Direction arrow (from -> to) cleanly separated from upright sine wave.
      final symPaint = Paint()
        ..color = paint.color
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      // Arrow offset perpendicular above axis (or left of vertical axis).
      final perpSign = math.cos(angle).abs() >= math.sin(angle).abs() ? 1.0 : -1.0;
      final arrowY = -5.5 * perpSign;
      final sineY = 5.5 * perpSign;
      final ax = radius * 0.52;
      canvas.drawLine(Offset(-ax, arrowY), Offset(ax, arrowY), symPaint);
      canvas.drawLine(Offset(ax - 4.0, arrowY - 3.2), Offset(ax, arrowY), symPaint);
      canvas.drawLine(Offset(ax - 4.0, arrowY + 3.2), Offset(ax, arrowY), symPaint);
      // Upright sine wave on opposite side of center.
      canvas.save();
      canvas.translate(0, sineY);
      canvas.rotate(-angle);
      _drawSineWave(canvas, Offset.zero, 6.0, 2.8, symPaint);
      canvas.restore();
    } else {
      _drawArrow(canvas, radius * 0.55, paint);
    }
  }

  void _drawDiamondSource(
    Canvas canvas,
    double radius,
    Color fillColor,
    Paint paint, {
    required double angle,
    required bool isVoltage,
  }) {
    final path = Path()
      ..moveTo(-radius, 0)
      ..lineTo(0, -radius * 0.85)
      ..lineTo(radius, 0)
      ..lineTo(0, radius * 0.85)
      ..close();
    canvas.drawPath(path, Paint()..color = fillColor);
    canvas.drawPath(path, paint);
    if (isVoltage) {
      _drawPlusMinus(canvas, radius * 0.42, angle, paint);
    } else {
      _drawArrow(canvas, radius * 0.48, paint);
    }
  }

  void _drawPlusMinus(Canvas canvas, double offset, double angle, Paint paint) {
    final signPaint = Paint()
      ..color = paint.color
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round;
    const s = 4.5;
    canvas.drawLine(Offset(-offset - s, 0), Offset(-offset + s, 0), signPaint);
    canvas.drawLine(Offset(-offset, -s), Offset(-offset, s), signPaint);
    final dx = math.cos(angle) * s;
    final dy = -math.sin(angle) * s;
    canvas.drawLine(
      Offset(offset - dx, -dy),
      Offset(offset + dx, dy),
      signPaint,
    );
  }

  void _drawArrow(Canvas canvas, double halfLen, Paint paint) {
    final arrowPaint = Paint()
      ..color = paint.color
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(Offset(-halfLen, 0), Offset(halfLen, 0), arrowPaint);
    canvas.drawLine(Offset(halfLen - 5.5, -5), Offset(halfLen, 0), arrowPaint);
    canvas.drawLine(Offset(halfLen - 5.5, 5), Offset(halfLen, 0), arrowPaint);
  }

  void _drawGround(Canvas canvas, Offset p, Color color, bool isSelected) {
    if (isSelected) {
      canvas.drawCircle(
        p + const Offset(0, 10),
        20,
        Paint()..color = color.withValues(alpha: 0.14),
      );
    }
    final paint = Paint()
      ..color = color
      ..strokeWidth = isSelected ? 2.8 : 2.1
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(p, p + const Offset(0, 10), paint);
    canvas.drawLine(p + const Offset(-13, 10), p + const Offset(13, 10), paint);
    canvas.drawLine(p + const Offset(-8, 16), p + const Offset(8, 16), paint);
    canvas.drawLine(
      p + const Offset(-3.5, 22),
      p + const Offset(3.5, 22),
      paint,
    );
  }

  void _drawPartLabel(
    Canvas canvas,
    SchematicPart part,
    Offset a,
    Offset b,
    Offset mid,
    Color accent,
  ) {
    final isHorizontal = (a.dy - b.dy).abs() < (a.dx - b.dx).abs();
    final valueText = _formatLabelValueText(part);
    final labelOffset = isHorizontal
        ? Offset(mid.dx, mid.dy - 28)
        : Offset(mid.dx + 28, mid.dy);

    final idPainter = TextPainter(
      text: TextSpan(
        text: part.id,
        style: engineeringTextStyle(
          color: accent,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final valPainter = TextPainter(
      text: TextSpan(
        text: valueText,
        style: engineeringTextStyle(
          color: partValueColor ?? colorScheme.onSurfaceVariant,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    if (isHorizontal) {
      valPainter.paint(
        canvas,
        Offset(mid.dx - valPainter.width / 2, mid.dy + 19),
      );
      idPainter.paint(
        canvas,
        Offset(
          labelOffset.dx - idPainter.width / 2,
          labelOffset.dy - idPainter.height / 2,
        ),
      );
    } else {
      idPainter.paint(
        canvas,
        Offset(labelOffset.dx, mid.dy - idPainter.height),
      );
      valPainter.paint(canvas, Offset(labelOffset.dx, mid.dy + 1));
    }
  }

  void _drawNodeBadges(Canvas canvas) {
    final highlightColor = _activeHighlightColor;
    final placements = computeNodeLabelPlacements(
      schematic: schematic,
      geometry: geometry,
      nodeOfPoint: nodeOfPoint,
      solution: solution,
      acSolution: acSolution,
      showNodeBadges: showNodeBadges,
    );

    for (final p in placements) {
      final isHighlighted = highlightedNodes.contains(p.node);
      final isError = errorIds.contains(p.node);
      final bgColor = isError
          ? colorScheme.errorContainer
          : isHighlighted
          ? highlightColor
          : (nodeBadgeBackgroundColor ?? colorScheme.secondaryContainer);
      final fgColor = isError
          ? colorScheme.onErrorContainer
          : isHighlighted
          ? colorScheme.onPrimary
          : (nodeBadgeForegroundColor ?? colorScheme.onSecondaryContainer);

      if (p.needsLeader) {
        canvas.drawLine(
          p.leaderStart,
          p.leaderEnd,
          Paint()
            ..color = fgColor.withValues(alpha: 0.45)
            ..strokeWidth = 1.0,
        );
        canvas.drawCircle(
          p.anchor,
          2.2,
          Paint()..color = fgColor.withValues(alpha: 0.65),
        );
      }

      final tp = TextPainter(
        text: TextSpan(
          text: p.text,
          style: engineeringTextStyle(
            color: fgColor,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final badgeRect = RRect.fromRectAndRadius(
        p.rect,
        const Radius.circular(6),
      );
      canvas.drawRRect(badgeRect, Paint()..color = bgColor);
      canvas.drawRRect(
        badgeRect,
        Paint()
          ..color = fgColor.withValues(alpha: 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
      tp.paint(
        canvas,
        Offset(
          badgeRect.left + (badgeRect.width - tp.width) / 2,
          badgeRect.top + (badgeRect.height - tp.height) / 2,
        ),
      );
    }
  }

  void _drawMultimeterProbes(Canvas canvas) {
    final halo = probeHaloColor ?? colorScheme.surface;
    final blackTip =
        blackProbeOffset ??
        (blackProbePoint != null ? geometry.toOffset(blackProbePoint!) : null);
    final redTip =
        redProbeOffset ??
        (redProbePoint != null ? geometry.toOffset(redProbePoint!) : null);
    if (blackTip != null) {
      _drawSingleProbe(
        canvas,
        blackTip,
        color: probeBlackColor ?? colorScheme.onSurface,
        halo: halo,
        symbol: '−',
        dxSign: -1,
      );
    }
    if (redTip != null) {
      _drawSingleProbe(
        canvas,
        redTip,
        color: probeRedColor ?? colorScheme.error,
        halo: halo,
        symbol: '+',
        dxSign: 1,
      );
    }
  }

  void _drawSingleProbe(
    Canvas canvas,
    Offset tip, {
    required Color color,
    required Color halo,
    required String symbol,
    required double dxSign,
  }) {
    // Tip halo and dot right on the probed point.
    canvas.drawCircle(tip, 7.5, Paint()..color = halo);
    canvas.drawCircle(tip, 4.5, Paint()..color = color);

    final badgeCenter = tip + Offset(dxSign * 16, -18);
    // Stem connecting tip to badge.
    canvas.drawLine(
      tip,
      badgeCenter,
      Paint()
        ..color = halo
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      tip,
      badgeCenter,
      Paint()
        ..color = color
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );

    // Contrasting badge with + / - glyph (not color alone).
    canvas.drawCircle(badgeCenter, 10.5, Paint()..color = halo);
    canvas.drawCircle(badgeCenter, 8.5, Paint()..color = color);

    final tp = TextPainter(
      text: TextSpan(
        text: symbol,
        style: TextStyle(
          color: halo,
          fontSize: 13,
          fontWeight: FontWeight.w900,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(badgeCenter.dx - tp.width / 2, badgeCenter.dy - tp.height / 2),
    );
  }

  void _drawDraftOverlays(Canvas canvas) {
    final previewColor = draftColor ?? colorScheme.tertiary;
    if (draftWirePoints.length >= 2) {
      final paint = Paint()
        ..color = previewColor
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      for (var i = 0; i < draftWirePoints.length - 1; i++) {
        canvas.drawLine(
          geometry.toOffset(draftWirePoints[i]),
          geometry.toOffset(draftWirePoints[i + 1]),
          paint,
        );
      }
    }

    if (draftPinStart != null) {
      final p = geometry.toOffset(draftPinStart!);
      canvas.drawCircle(
        p,
        7,
        Paint()..color = previewColor.withValues(alpha: 0.35),
      );
      canvas.drawCircle(p, 4, Paint()..color = previewColor);
    }

    if (hoverPoint != null && editMode) {
      final p = geometry.toOffset(hoverPoint!);
      canvas.drawCircle(
        p,
        8,
        Paint()
          ..color = colorScheme.primary.withValues(alpha: 0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      canvas.drawCircle(p, 3.2, Paint()..color = colorScheme.primary);
    }
  }

  void _drawComplexWireCurrents(Canvas canvas) {
    final cwc = complexWireCurrents;
    if (cwc == null) return;
    final arrowColor = colorScheme.primary;
    final bgColor = nodeBadgeBackgroundColor ?? colorScheme.surface;
    final fgColor = nodeBadgeForegroundColor ?? colorScheme.onSurface;

    for (final seg in cwc.segments) {
      final a = geometry.toOffset(seg.from);
      final b = geometry.toOffset(seg.to);
      final diff = b - a;
      final len = diff.distance;
      if (len < 18.0) continue;
      final dir = Offset(diff.dx / len, diff.dy / len);
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final perp = Offset(-dir.dy, dir.dx);

      if (!seg.isZero) {
        final tip = mid + dir * 6.0;
        final back = mid - dir * 5.0;
        final wingPaint = Paint()
          ..color = arrowColor
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
        canvas.drawLine(tip, back + perp * 4.5, wingPaint);
        canvas.drawLine(tip, back - perp * 4.5, wingPaint);
      }

      final label = seg.isZero ? '0 A' : formatAcPhasorPolar(seg.current, 'A');
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: engineeringTextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: seg.isZero ? fgColor.withValues(alpha: 0.72) : arrowColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final labelOffset = perp.dy < 0 ? perp : Offset(-perp.dx, -perp.dy);
      final center = mid + labelOffset * 13.0;
      final rect = Rect.fromCenter(
        center: center,
        width: tp.width + 6,
        height: tp.height + 3,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()..color = bgColor.withValues(alpha: 0.92),
      );
      tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant SchematicPainter oldDelegate) {
    return oldDelegate.schematic != schematic ||
        oldDelegate.geometry.canvasSize != geometry.canvasSize ||
        oldDelegate.nodeOfPoint != nodeOfPoint ||
        oldDelegate.solution != solution ||
        oldDelegate.acSolution != acSolution ||
        oldDelegate.complexWireCurrents != complexWireCurrents ||
        oldDelegate.showWireCurrents != showWireCurrents ||
        oldDelegate.selectedPartId != selectedPartId ||
        oldDelegate.highlightedPartIds != highlightedPartIds ||
        oldDelegate.highlightedNodes != highlightedNodes ||
        oldDelegate.errorIds != errorIds ||
        oldDelegate.hoverPoint != hoverPoint ||
        oldDelegate.draftWirePoints != draftWirePoints ||
        oldDelegate.draftPinStart != draftPinStart ||
        oldDelegate.showNodeBadges != showNodeBadges ||
        oldDelegate.showReferenceArrows != showReferenceArrows ||
        oldDelegate.editMode != editMode ||
        oldDelegate.wireColor != wireColor ||
        oldDelegate.incompleteColor != incompleteColor ||
        oldDelegate.incompleteFill != incompleteFill ||
        oldDelegate.stepHighlightColor != stepHighlightColor ||
        oldDelegate.highlightedFromStep != highlightedFromStep ||
        oldDelegate.probeWireFrom != probeWireFrom ||
        oldDelegate.probeWireTo != probeWireTo ||
        oldDelegate.probeWireColor != probeWireColor ||
        oldDelegate.probeNodePoint != probeNodePoint ||
        oldDelegate.nodeBadgeBackgroundColor != nodeBadgeBackgroundColor ||
        oldDelegate.nodeBadgeForegroundColor != nodeBadgeForegroundColor ||
        oldDelegate.draftColor != draftColor ||
        oldDelegate.gridLineColor != gridLineColor ||
        oldDelegate.gridDotColor != gridDotColor ||
        oldDelegate.partValueColor != partValueColor ||
        oldDelegate.redProbePoint != redProbePoint ||
        oldDelegate.blackProbePoint != blackProbePoint ||
        oldDelegate.redProbeOffset != redProbeOffset ||
        oldDelegate.blackProbeOffset != blackProbeOffset ||
        oldDelegate.meterWireMarkerOffset != meterWireMarkerOffset ||
        oldDelegate.probeRedColor != probeRedColor ||
        oldDelegate.probeBlackColor != probeBlackColor ||
        oldDelegate.probeHaloColor != probeHaloColor ||
        oldDelegate.visibleSceneRect != visibleSceneRect ||
        oldDelegate.viewportScale != viewportScale ||
        oldDelegate.colorScheme != colorScheme;
  }
}
