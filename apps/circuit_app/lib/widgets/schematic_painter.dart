import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/equation_formatter.dart';
import '../utils/grid_geometry.dart';

class SchematicPainter extends CustomPainter {
  SchematicPainter({
    required this.schematic,
    required this.geometry,
    required this.colorScheme,
    this.nodeOfPoint,
    this.solution,
    this.selectedPartId,
    this.highlightedPartIds = const {},
    this.highlightedNodes = const {},
    this.errorIds = const {},
    this.hoverPoint,
    this.draftWirePoints = const [],
    this.draftPinStart,
    this.showNodeBadges = true,
    this.showGrid = true,
    this.editMode = false,
  });

  final Schematic schematic;
  final GridGeometry geometry;
  final ColorScheme colorScheme;
  final Map<GridPoint, String>? nodeOfPoint;
  final Solution? solution;
  final String? selectedPartId;
  final Set<String> highlightedPartIds;
  final Set<String> highlightedNodes;
  final Set<String> errorIds;
  final GridPoint? hoverPoint;
  final List<GridPoint> draftWirePoints;
  final GridPoint? draftPinStart;
  final bool showNodeBadges;
  final bool showGrid;
  final bool editMode;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = colorScheme.surface;
    canvas.drawRect(Offset.zero & size, bgPaint);

    if (showGrid) {
      _drawGrid(canvas, size);
    }

    _drawWires(canvas);
    _drawJunctionDots(canvas);

    for (final part in schematic.parts) {
      _drawPart(canvas, part);
    }

    if (showNodeBadges && nodeOfPoint != null) {
      _drawNodeBadges(canvas);
    }

    _drawDraftOverlays(canvas);
  }

  void _drawGrid(Canvas canvas, Size size) {
    final minorPaint = Paint()
      ..color = colorScheme.outlineVariant.withValues(alpha: editMode ? 0.45 : 0.25)
      ..strokeWidth = 1.0;

    final dotPaint = Paint()
      ..color = colorScheme.outline.withValues(alpha: editMode ? 0.4 : 0.22);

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
                ? colorScheme.primary
                : const Color(0xFF1E3A5F);

        final paint = Paint()
          ..color = color
          ..strokeWidth = (isHighlighted || isError) ? 3.4 : 2.3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawLine(p1, p2, paint);
      }
    }
  }

  void _drawJunctionDots(Canvas canvas) {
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

    // Check T-junctions where a point lies strictly inside another wire segment.
    final allPts = degree.keys.toList();
    for (final pt in allPts) {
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
              ? colorScheme.primary
              : const Color(0xFF1E3A5F);
      canvas.drawCircle(
        geometry.toOffset(pt),
        4.2,
        Paint()..color = dotColor,
      );
    }
  }

  void _drawPart(Canvas canvas, SchematicPart part) {
    final isSelected = part.id == selectedPartId;
    final isHighlighted = highlightedPartIds.contains(part.id);
    final isError = errorIds.contains(part.id);
    final isMissingValue = part.type != PartType.gnd && part.value == null;

    final accent = isError
        ? colorScheme.error
        : isMissingValue
            ? const Color(0xFFD97706)
            : (isSelected || isHighlighted)
                ? colorScheme.primary
                : const Color(0xFF1E3A5F);

    if (part.type == PartType.gnd) {
      _drawGround(canvas, geometry.toOffset(part.pins[0]), accent, isSelected);
      return;
    }

    final a = geometry.toOffset(part.pins[0]);
    final b = geometry.toOffset(part.pins[1]);
    final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    final diff = b - a;
    final dist = diff.distance;
    if (dist < 1e-3) return;
    final angle = math.atan2(diff.dy, diff.dx);

    final strokeWidth = (isSelected || isHighlighted || isError || isMissingValue)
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
        : isMissingValue
            ? const Color(0xFFFEF3C7)
            : (isSelected || isHighlighted)
                ? colorScheme.primaryContainer.withValues(alpha: 0.55)
                : colorScheme.surface;

    final halfBody = math.min(24.0, dist * 0.36);

    canvas.save();
    canvas.translate(mid.dx, mid.dy);
    canvas.rotate(angle);

    // Selection or warning glow halo.
    if (isSelected || isHighlighted || isError || isMissingValue) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: dist + 8,
            height: 44,
          ),
          const Radius.circular(10),
        ),
        Paint()..color = accent.withValues(alpha: 0.12),
      );
    }

    // Leads from pins to symbol body.
    canvas.drawLine(Offset(-dist / 2, 0), Offset(-halfBody, 0), bodyPaint);
    canvas.drawLine(Offset(halfBody, 0), Offset(dist / 2, 0), bodyPaint);

    switch (part.type) {
      case PartType.r:
        _drawResistorBody(canvas, halfBody, bodyPaint);
      case PartType.v:
        _drawCircleSource(canvas, 20.0, fillColor, bodyPaint, isVoltage: true);
      case PartType.i:
        _drawCircleSource(canvas, 20.0, fillColor, bodyPaint, isVoltage: false);
      case PartType.vcvs:
      case PartType.ccvs:
        _drawDiamondSource(canvas, 22.0, fillColor, bodyPaint, isVoltage: true);
      case PartType.vccs:
      case PartType.cccs:
        _drawDiamondSource(canvas, 22.0, fillColor, bodyPaint, isVoltage: false);
      case PartType.gnd:
        break;
    }

    canvas.restore();

    // Terminal pin dots in edit mode or when selected.
    if (editMode || isSelected) {
      final pinPaint = Paint()..color = accent;
      canvas.drawCircle(a, 3.5, pinPaint);
      canvas.drawCircle(b, 3.5, pinPaint);
    }

    // Label ID and value neatly outside the symbol.
    _drawPartLabel(canvas, part, a, b, mid, accent);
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

  void _drawCircleSource(
    Canvas canvas,
    double radius,
    Color fillColor,
    Paint paint, {
    required bool isVoltage,
  }) {
    canvas.drawCircle(Offset.zero, radius, Paint()..color = fillColor);
    canvas.drawCircle(Offset.zero, radius, paint);
    if (isVoltage) {
      _drawPlusMinus(canvas, radius * 0.48, paint);
    } else {
      _drawArrow(canvas, radius * 0.55, paint);
    }
  }

  void _drawDiamondSource(
    Canvas canvas,
    double radius,
    Color fillColor,
    Paint paint, {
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
      _drawPlusMinus(canvas, radius * 0.42, paint);
    } else {
      _drawArrow(canvas, radius * 0.48, paint);
    }
  }

  void _drawPlusMinus(Canvas canvas, double offset, Paint paint) {
    // Remember pin 0 is at -dist/2 (+ terminal) and pin 1 is at +dist/2 (- terminal).
    final signPaint = Paint()
      ..color = paint.color
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round;
    const s = 4.5;
    // Plus at -offset
    canvas.drawLine(Offset(-offset - s, 0), Offset(-offset + s, 0), signPaint);
    canvas.drawLine(Offset(-offset, -s), Offset(-offset, s), signPaint);
    // Minus at +offset (perpendicular to lead? Keep bar aligned nicely)
    canvas.drawLine(Offset(offset, -s), Offset(offset, s), signPaint);
  }

  void _drawArrow(Canvas canvas, double halfLen, Paint paint) {
    // Positive current flows from pin 0 (-x) to pin 1 (+x).
    final arrowPaint = Paint()
      ..color = paint.color
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(Offset(-halfLen, 0), Offset(halfLen, 0), arrowPaint);
    canvas.drawLine(
      Offset(halfLen - 5.5, -5),
      Offset(halfLen, 0),
      arrowPaint,
    );
    canvas.drawLine(
      Offset(halfLen - 5.5, 5),
      Offset(halfLen, 0),
      arrowPaint,
    );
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
    canvas.drawLine(p + const Offset(-3.5, 22), p + const Offset(3.5, 22), paint);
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
    final valueText = _labelValueText(part);
    final labelOffset = isHorizontal
        ? Offset(mid.dx, mid.dy - 28)
        : Offset(mid.dx + 28, mid.dy);

    final idPainter = TextPainter(
      text: TextSpan(
        text: part.id,
        style: TextStyle(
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
        style: TextStyle(
          color: colorScheme.onSurfaceVariant,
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
        Offset(labelOffset.dx - idPainter.width / 2, labelOffset.dy - idPainter.height / 2),
      );
    } else {
      idPainter.paint(
        canvas,
        Offset(labelOffset.dx, mid.dy - idPainter.height),
      );
      valPainter.paint(
        canvas,
        Offset(labelOffset.dx, mid.dy + 1),
      );
    }
  }

  String _labelValueText(SchematicPart part) {
    final base = formatPartValue(part.type, part.value);
    final ctrl = part.control;
    if (ctrl == null) return base;
    if (ctrl.isCurrent) {
      return '$base·I(${ctrl.current})';
    }
    return '$base·${formatVoltageControlSummary(ctrl.voltage!)}';
  }

  void _drawNodeBadges(Canvas canvas) {
    final mapping = nodeOfPoint!;
    // Pick one representative point per node (prefer topmost-leftmost corner/pin).
    final repPoint = <String, GridPoint>{};
    for (final entry in mapping.entries) {
      final node = entry.value;
      if (node == '0') continue;
      final pt = entry.key;
      final prev = repPoint[node];
      if (prev == null ||
          pt.y < prev.y ||
          (pt.y == prev.y && pt.x < prev.x)) {
        repPoint[node] = pt;
      }
    }

    for (final entry in repPoint.entries) {
      final node = entry.key;
      final pos = geometry.toOffset(entry.value);
      final voltage = solution?.nodeVoltages[node];
      final text = voltage != null
          ? 'N$node: ${formatVoltage(voltage)}'
          : 'N$node';

      final isHighlighted = highlightedNodes.contains(node);
      final isError = errorIds.contains(node);
      final bgColor = isError
          ? colorScheme.errorContainer
          : isHighlighted
              ? colorScheme.primary
              : colorScheme.secondaryContainer;
      final fgColor = isError
          ? colorScheme.onErrorContainer
          : isHighlighted
              ? colorScheme.onPrimary
              : colorScheme.onSecondaryContainer;

      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: fgColor,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final badgeRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: pos + const Offset(0, -18),
          width: tp.width + 10,
          height: tp.height + 6,
        ),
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

  void _drawDraftOverlays(Canvas canvas) {
    if (draftWirePoints.length >= 2) {
      final paint = Paint()
        ..color = colorScheme.tertiary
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
        Paint()..color = colorScheme.tertiary.withValues(alpha: 0.35),
      );
      canvas.drawCircle(p, 4, Paint()..color = colorScheme.tertiary);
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
      canvas.drawCircle(
        p,
        3.2,
        Paint()..color = colorScheme.primary,
      );
    }
  }

  @override
  bool shouldRepaint(covariant SchematicPainter oldDelegate) {
    return oldDelegate.schematic != schematic ||
        oldDelegate.geometry.canvasSize != geometry.canvasSize ||
        oldDelegate.nodeOfPoint != nodeOfPoint ||
        oldDelegate.solution != solution ||
        oldDelegate.selectedPartId != selectedPartId ||
        oldDelegate.highlightedPartIds != highlightedPartIds ||
        oldDelegate.highlightedNodes != highlightedNodes ||
        oldDelegate.errorIds != errorIds ||
        oldDelegate.hoverPoint != hoverPoint ||
        oldDelegate.draftWirePoints != draftWirePoints ||
        oldDelegate.draftPinStart != draftPinStart ||
        oldDelegate.showNodeBadges != showNodeBadges ||
        oldDelegate.editMode != editMode;
  }
}
