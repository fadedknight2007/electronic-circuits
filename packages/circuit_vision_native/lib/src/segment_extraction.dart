import 'dart:math' as math;

import 'package:circuit_vision/circuit_vision.dart';

/// Orientation of a single axis-aligned line extracted from H/V openings.
enum AxisLineOrientation { horizontal, vertical }

/// Raw axis-aligned line candidate extracted from a connected component.
class AxisLineCandidate {
  const AxisLineCandidate({
    required this.orientation,
    required this.start,
    required this.end,
    required this.center,
    required this.thickness,
    required this.fillRatio,
  });

  final AxisLineOrientation orientation;
  final double start;
  final double end;
  final double center;
  final double thickness;
  final double fillRatio;

  double get length => end - start;
}

/// Merges fragmented collinear line candidates along the same axis and converts
/// them into [DetectedSegment]s scaled from working pixels to cropped pixels.
List<DetectedSegment> mergeAndScaleAxisLines({
  required List<AxisLineCandidate> candidates,
  required double mergeGapPx,
  required double mergeOffsetPx,
  required double minLengthPx,
  required double scaleX,
  required double scaleY,
}) {
  final horizontal = candidates
      .where((c) => c.orientation == AxisLineOrientation.horizontal)
      .toList();
  final vertical = candidates
      .where((c) => c.orientation == AxisLineOrientation.vertical)
      .toList();

  final mergedH = _mergeGroup(
    horizontal,
    mergeGapPx: mergeGapPx,
    mergeOffsetPx: mergeOffsetPx,
  );
  final mergedV = _mergeGroup(
    vertical,
    mergeGapPx: mergeGapPx,
    mergeOffsetPx: mergeOffsetPx,
  );

  final segments = <DetectedSegment>[];
  for (final line in mergedH) {
    if (line.length < minLengthPx) continue;
    final y = line.center * scaleY;
    segments.add(
      DetectedSegment(
        p1: PixelPoint(line.start * scaleX, y),
        p2: PixelPoint(line.end * scaleX, y),
        score: (0.5 + 0.5 * line.fillRatio).clamp(0.0, 1.0),
      ),
    );
  }
  for (final line in mergedV) {
    if (line.length < minLengthPx) continue;
    final x = line.center * scaleX;
    segments.add(
      DetectedSegment(
        p1: PixelPoint(x, line.start * scaleY),
        p2: PixelPoint(x, line.end * scaleY),
        score: (0.5 + 0.5 * line.fillRatio).clamp(0.0, 1.0),
      ),
    );
  }
  return segments;
}

List<AxisLineCandidate> _mergeGroup(
  List<AxisLineCandidate> group, {
  required double mergeGapPx,
  required double mergeOffsetPx,
}) {
  if (group.length <= 1) return group;

  final sorted = List<AxisLineCandidate>.from(group)
    ..sort((a, b) {
      final byCenter = a.center.compareTo(b.center);
      if (byCenter != 0) return byCenter;
      return a.start.compareTo(b.start);
    });

  final merged = <AxisLineCandidate>[];
  for (final cand in sorted) {
    var didMerge = false;
    for (var i = 0; i < merged.length; i++) {
      final cur = merged[i];
      if ((cand.center - cur.center).abs() > mergeOffsetPx) continue;
      final gap = math.max(cand.start - cur.end, cur.start - cand.end);
      if (gap <= mergeGapPx) {
        final curW = math.max(1.0, cur.length);
        final candW = math.max(1.0, cand.length);
        final totalW = curW + candW;
        merged[i] = AxisLineCandidate(
          orientation: cur.orientation,
          start: math.min(cur.start, cand.start),
          end: math.max(cur.end, cand.end),
          center: (cur.center * curW + cand.center * candW) / totalW,
          thickness: math.max(cur.thickness, cand.thickness),
          fillRatio: (cur.fillRatio * curW + cand.fillRatio * candW) / totalW,
        );
        didMerge = true;
        break;
      }
    }
    if (!didMerge) {
      merged.add(cand);
    }
  }
  return merged;
}
