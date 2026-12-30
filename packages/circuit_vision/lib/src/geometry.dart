import 'dart:math' as math;

import 'models.dart';

enum Axis { horizontal, vertical }

class OrthoSegment {
  const OrthoSegment({
    required this.axis,
    required this.perp,
    required this.start,
    required this.end,
  });

  final Axis axis;
  final double perp;
  final double start;
  final double end;

  double get length => end - start;

  PixelPoint get p1 => axis == Axis.horizontal
      ? PixelPoint(start, perp)
      : PixelPoint(perp, start);

  PixelPoint get p2 =>
      axis == Axis.horizontal ? PixelPoint(end, perp) : PixelPoint(perp, end);

  OrthoSegment withRange(double newStart, double newEnd) =>
      OrthoSegment(axis: axis, perp: perp, start: newStart, end: newEnd);
}

class SnappedSegment {
  const SnappedSegment({
    required this.axis,
    required this.perp,
    required this.start,
    required this.end,
    required this.origPerp,
  });

  final Axis axis;
  final int perp;
  final int start;
  final int end;
  final double origPerp;
}

class SnapAxisMap {
  SnapAxisMap._(this._values, this._gridValues);

  final List<double> _values;
  final List<int> _gridValues;

  int snap(double value) {
    // Values are exact copies of inputs, so binary search finds exact match.
    var lo = 0;
    var hi = _values.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final v = _values[mid];
      if (v == value) {
        return _gridValues[mid];
      }
      if (v < value) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    throw StateError('Value $value was not registered in SnapAxisMap.');
  }
}

double distance(PixelPoint a, PixelPoint b) {
  final dx = a.x - b.x;
  final dy = a.y - b.y;
  return math.sqrt(dx * dx + dy * dy);
}

PixelBox boxOfPoints(List<PixelPoint> points) {
  var minX = points.first.x;
  var maxX = points.first.x;
  var minY = points.first.y;
  var maxY = points.first.y;
  for (var i = 1; i < points.length; i++) {
    final p = points[i];
    if (p.x < minX) minX = p.x;
    if (p.x > maxX) maxX = p.x;
    if (p.y < minY) minY = p.y;
    if (p.y > maxY) maxY = p.y;
  }
  return PixelBox(minX, minY, maxX, maxY);
}

double computeMedian(List<double> values) {
  final sorted = List<double>.from(values)..sort();
  final n = sorted.length;
  final mid = n ~/ 2;
  if (n.isOdd) {
    return sorted[mid];
  }
  return (sorted[mid - 1] + sorted[mid]) / 2.0;
}

int compareBoxes(PixelBox a, PixelBox b) {
  var cmp = a.centerY.compareTo(b.centerY);
  if (cmp != 0) return cmp;
  cmp = a.centerX.compareTo(b.centerX);
  if (cmp != 0) return cmp;
  cmp = a.left.compareTo(b.left);
  if (cmp != 0) return cmp;
  cmp = a.top.compareTo(b.top);
  if (cmp != 0) return cmp;
  cmp = a.right.compareTo(b.right);
  if (cmp != 0) return cmp;
  return a.bottom.compareTo(b.bottom);
}

/// Clusters all [rawValues] where each cluster spans at most [maxSpan],
/// assigning strictly increasing integer grid values derived from
/// `round(mean / cellSize)`.
SnapAxisMap buildSnapAxisMap(
  List<double> rawValues, {
  required double maxSpan,
  required double cellSize,
}) {
  if (rawValues.isEmpty) {
    return SnapAxisMap._(const [], const []);
  }
  final sorted = List<double>.from(rawValues)..sort();
  final uniqueValues = <double>[sorted.first];
  final uniqueCounts = <int>[1];
  for (var i = 1; i < sorted.length; i++) {
    final v = sorted[i];
    if (v == uniqueValues.last) {
      uniqueCounts[uniqueCounts.length - 1]++;
    } else {
      uniqueValues.add(v);
      uniqueCounts.add(1);
    }
  }

  final clusterMeans = <double>[];
  final valueToCluster = List<int>.filled(uniqueValues.length, 0);

  var clusterStart = uniqueValues.first;
  var clusterSum = uniqueValues.first * uniqueCounts.first;
  var clusterCount = uniqueCounts.first;
  var clusterIdx = 0;

  for (var i = 1; i < uniqueValues.length; i++) {
    final v = uniqueValues[i];
    final c = uniqueCounts[i];
    if (v - clusterStart <= maxSpan) {
      clusterSum += v * c;
      clusterCount += c;
      valueToCluster[i] = clusterIdx;
    } else {
      clusterMeans.add(clusterSum / clusterCount);
      clusterIdx++;
      clusterStart = v;
      clusterSum = v * c;
      clusterCount = c;
      valueToCluster[i] = clusterIdx;
    }
  }
  clusterMeans.add(clusterSum / clusterCount);

  final clusterGrid = List<int>.filled(clusterMeans.length, 0);
  for (var i = 0; i < clusterMeans.length; i++) {
    var g = (clusterMeans[i] / cellSize).round();
    if (i > 0 && g <= clusterGrid[i - 1]) {
      g = clusterGrid[i - 1] + 1;
    }
    clusterGrid[i] = g;
  }

  final gridValues = [
    for (var i = 0; i < uniqueValues.length; i++)
      clusterGrid[valueToCluster[i]],
  ];
  return SnapAxisMap._(uniqueValues, gridValues);
}
