import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/equation_formatter.dart';
import '../utils/grid_geometry.dart';
import '../utils/typography.dart';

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
    this.showReferenceArrows = true,
    this.showGrid = true,
    this.editMode = false,
    this.wireColor = const Color(0xFF1E3A5F),
    this.incompleteColor = const Color(0xFFD97706),
    this.incompleteFill = const Color(0xFFFEF3C7),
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
  final bool showReferenceArrows;
  final bool showGrid;
  final bool editMode;
  final Color wireColor;
  final Color incompleteColor;
  final Color incompleteFill;

  /// Computes the tight visual bounding box in canvas coordinates covering
  /// all wires, part symbols, part labels, ground drops, and node badges.
  static Rect computeContentBounds({
    required Schematic schematic,
    required GridGeometry geometry,
    Map<GridPoint, String>? nodeOfPoint,
    Solution? solution,
    bool showNodeBadges = true,
    bool showReferenceArrows = true,
  }) {
    if (schematic.parts.isEmpty && schematic.wires.isEmpty) {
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

      final a = geometry.toOffset(part.pins[0]);
      final b = geometry.toOffset(part.pins[1]);
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final isHorizontal = (a.dy - b.dy).abs() < (a.dx - b.dx).abs();

      // Include pins and rotated symbol body halo.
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

    if (showNodeBadges && nodeOfPoint != null) {
      final repPoint = _representativeNodePoints(nodeOfPoint);
      for (final entry in repPoint.entries) {
        final node = entry.key;
        final pos = geometry.toOffset(entry.value);
        final voltage = solution?.nodeVoltages[node];
        final text = voltage != null
            ? 'N$node: ${formatVoltage(voltage)}'
            : 'N$node';
        final estWidth = text.length * 6.8 + 14.0;
        const estHeight = 22.0;
        final center = pos + const Offset(0, -18);
        includeRect(
          Rect.fromCenter(center: center, width: estWidth, height: estHeight),
        );
      }
    }

    if (!minX.isFinite || !minY.isFinite) {
      return Offset.zero & geometry.canvasSize;
    }

    // Clamp modestly inside the canvas while still adding a small visual safety margin.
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
    final base = formatPartValue(part.type, part.value);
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
      ..color = colorScheme.outlineVariant.withValues(
        alpha: editMode ? 0.45 : 0.25,
      )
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
          : wireColor;
      canvas.drawCircle(geometry.toOffset(pt), 4.2, Paint()..color = dotColor);
    }
  }

  void _drawPart(Canvas canvas, SchematicPart part) {
    final isSelected = part.id == selectedPartId;
    final isHighlighted = highlightedPartIds.contains(part.id);
    final isError = errorIds.contains(part.id);
    final isMissingValue = part.type != PartType.gnd && part.value == null;
    final isMissingControl =
        part.type.controlKind != ControlKind.none && part.control == null;
    final isIncomplete = isMissingValue || isMissingControl;

    final accent = isError
        ? colorScheme.error
        : isIncomplete
        ? incompleteColor
        : (isSelected || isHighlighted)
        ? colorScheme.primary
        : wireColor;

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
        ? colorScheme.primaryContainer.withValues(alpha: 0.55)
        : colorScheme.surface;

    final halfBody = math.min(24.0, dist * 0.36);
    final halfSymbol = switch (part.type) {
      PartType.r => halfBody,
      PartType.v || PartType.i => 20.0,
      PartType.vcvs || PartType.ccvs || PartType.vccs || PartType.cccs => 22.0,
      PartType.gnd => 0.0,
    };

    canvas.save();
    canvas.translate(mid.dx, mid.dy);
    canvas.rotate(angle);

    // Selection or warning glow halo.
    if (isSelected || isHighlighted || isError || isIncomplete) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: dist + 8, height: 44),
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
        _drawCircleSource(
          canvas,
          20.0,
          fillColor,
          bodyPaint,
          angle: angle,
          isVoltage: true,
        );
      case PartType.i:
        _drawCircleSource(
          canvas,
          20.0,
          fillColor,
          bodyPaint,
          angle: angle,
          isVoltage: false,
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

    // Terminal pin dots in edit mode or when selected.
    if (editMode || isSelected) {
      final pinPaint = Paint()..color = accent;
      canvas.drawCircle(a, 3.5, pinPaint);
      canvas.drawCircle(b, 3.5, pinPaint);
    }

    // Show passive voltage polarity (+ at pin a, − at pin b) on every
    // two-terminal element when reference arrows are enabled.
    if (showReferenceArrows) {
      _drawPinPolarityBadges(canvas, a, b, accent);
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

    // Place chevron along the outgoing lead (toward pin b) when there is room,
    // or neatly beside the body for very short 1-unit parts.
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
    // Place horizontal marks below the pins to avoid node badges above them;
    // place vertical marks to the left to avoid ID/value labels on the right.
    final side = isHorizontal ? const Offset(0, 11) : const Offset(-11, 0);
    final inset = math.min(8.0, dist * 0.14);
    final signPaint = Paint()
      ..color = accent.withValues(alpha: 0.9)
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round;
    const s = 3.4;
    final pa = a + u * inset + side;
    final pb = b - u * inset + side;
    // + at pin a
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
    // − at pin b
    canvas.drawLine(
      pb + const Offset(-s, 0),
      pb + const Offset(s, 0),
      signPaint,
    );
  }

  void _drawCircleSource(
    Canvas canvas,
    double radius,
    Color fillColor,
    Paint paint, {
    required double angle,
    required bool isVoltage,
  }) {
    canvas.drawCircle(Offset.zero, radius, Paint()..color = fillColor);
    canvas.drawCircle(Offset.zero, radius, paint);
    if (isVoltage) {
      _drawPlusMinus(canvas, radius * 0.48, angle, paint);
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
    // Remember pin 0 is at -dist/2 (+ terminal) and pin 1 is at +dist/2 (- terminal).
    final signPaint = Paint()
      ..color = paint.color
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round;
    const s = 4.5;
    // Plus at -offset (rotation-invariant).
    canvas.drawLine(Offset(-offset - s, 0), Offset(-offset + s, 0), signPaint);
    canvas.drawLine(Offset(-offset, -s), Offset(-offset, s), signPaint);
    // Minus at +offset kept visually horizontal in screen coordinates.
    final dx = math.cos(angle) * s;
    final dy = -math.sin(angle) * s;
    canvas.drawLine(
      Offset(offset - dx, -dy),
      Offset(offset + dx, dy),
      signPaint,
    );
  }

  void _drawArrow(Canvas canvas, double halfLen, Paint paint) {
    // Positive current flows from pin 0 (-x) to pin 1 (+x).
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
    final repPoint = _representativeNodePoints(nodeOfPoint!);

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
          style: engineeringTextStyle(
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
      canvas.drawCircle(p, 3.2, Paint()..color = colorScheme.primary);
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
        oldDelegate.showReferenceArrows != showReferenceArrows ||
        oldDelegate.editMode != editMode ||
        oldDelegate.wireColor != wireColor ||
        oldDelegate.incompleteColor != incompleteColor ||
        oldDelegate.incompleteFill != incompleteFill ||
        oldDelegate.colorScheme != colorScheme;
  }
}
