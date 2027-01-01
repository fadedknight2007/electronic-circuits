import 'dart:ui';

import 'package:circuit_core/circuit_core.dart';

/// Shared coordinate mapping between integer [GridPoint]s and canvas pixels.
class GridGeometry {
  const GridGeometry({
    this.cellSize = 56.0,
    this.origin = const Offset(56, 56),
    this.minX = 0,
    this.maxX = 12,
    this.minY = 0,
    this.maxY = 6,
    this.clampToBounds = true,
  });

  /// Fixed origin mapping independent of schematic content, allowing arbitrary
  /// negative and large positive coordinates without shifting existing parts.
  const GridGeometry.unbounded({
    this.cellSize = 56.0,
    this.origin = const Offset(56, 56),
  }) : minX = 0,
       maxX = 12,
       minY = 0,
       maxY = 6,
       clampToBounds = false;

  final double cellSize;
  final Offset origin;
  final int minX;
  final int maxX;
  final int minY;
  final int maxY;
  final bool clampToBounds;

  Size get canvasSize => Size(
    (maxX - minX) * cellSize + origin.dx * 2,
    (maxY - minY) * cellSize + origin.dy * 2,
  );

  Offset toOffset(GridPoint pt) => Offset(
    origin.dx + (pt.x - minX) * cellSize,
    origin.dy + (pt.y - minY) * cellSize,
  );

  GridPoint snapToGrid(Offset position) {
    final gx = ((position.dx - origin.dx) / cellSize).round() + minX;
    final gy = ((position.dy - origin.dy) / cellSize).round() + minY;
    if (!clampToBounds) {
      return GridPoint(gx, gy);
    }
    return GridPoint(gx.clamp(minX, maxX), gy.clamp(minY, maxY));
  }

  /// Converts a scene-space [position] to fractional grid coordinates.
  (double gx, double gy) toGridDouble(Offset position) => (
    (position.dx - origin.dx) / cellSize + minX,
    (position.dy - origin.dy) / cellSize + minY,
  );

  /// Computes a comfortable bounding box around a [schematic] with margin.
  factory GridGeometry.forSchematic(
    Schematic schematic, {
    double cellSize = 56.0,
    int minCols = 12,
    int minRows = 6,
    int padding = 1,
    bool clampToBounds = true,
  }) {
    var minX = 0;
    var maxX = minCols;
    var minY = 0;
    var maxY = minRows;

    void include(GridPoint pt) {
      if (pt.x - padding < minX) minX = pt.x - padding;
      if (pt.x + padding > maxX) maxX = pt.x + padding;
      if (pt.y - padding < minY) minY = pt.y - padding;
      if (pt.y + padding > maxY) maxY = pt.y + padding;
    }

    for (final part in schematic.parts) {
      for (final pin in part.pins) {
        include(pin);
      }
    }
    for (final wire in schematic.wires) {
      for (final pt in wire) {
        include(pt);
      }
    }

    return GridGeometry(
      cellSize: cellSize,
      origin: Offset(cellSize, cellSize),
      minX: minX,
      maxX: maxX,
      minY: minY,
      maxY: maxY,
      clampToBounds: clampToBounds,
    );
  }
}

/// Returns shortest distance from point [p] to line segment [a]-[b].
double distanceToSegment(Offset p, Offset a, Offset b) {
  final dx = b.dx - a.dx;
  final dy = b.dy - a.dy;
  final lenSq = dx * dx + dy * dy;
  if (lenSq == 0.0) return (p - a).distance;
  final t = (((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / lenSq).clamp(0.0, 1.0);
  final proj = Offset(a.dx + t * dx, a.dy + t * dy);
  return (p - proj).distance;
}

/// Builds an orthogonal L-shaped path from [start] to [end].
List<GridPoint> orthogonalPath(
  GridPoint start,
  GridPoint end, {
  bool horizontalFirst = true,
}) {
  if (start == end) return [start];
  if (start.x == end.x || start.y == end.y) return [start, end];
  final corner = horizontalFirst
      ? GridPoint(end.x, start.y)
      : GridPoint(start.x, end.y);
  return [start, corner, end];
}

/// True when [pt] lies on the orthogonal segment [a]-[b].
bool pointOnOrthogonalSegment(GridPoint pt, GridPoint a, GridPoint b) {
  if (a.y == b.y && pt.y == a.y) {
    final lo = a.x < b.x ? a.x : b.x;
    final hi = a.x > b.x ? a.x : b.x;
    return pt.x >= lo && pt.x <= hi;
  }
  if (a.x == b.x && pt.x == a.x) {
    final lo = a.y < b.y ? a.y : b.y;
    final hi = a.y > b.y ? a.y : b.y;
    return pt.y >= lo && pt.y <= hi;
  }
  return false;
}
