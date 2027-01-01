import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';

import 'geometry.dart';
import 'models.dart';

const double _eps = 1e-9;

int _compareComponentsForNms(DetectedComponent a, DetectedComponent b) {
  var cmp = b.score.compareTo(a.score);
  if (cmp != 0) return cmp;
  cmp = compareBoxes(a.box, b.box);
  if (cmp != 0) return cmp;
  cmp = a.kind.index.compareTo(b.kind.index);
  if (cmp != 0) return cmp;
  cmp = a.pins.length.compareTo(b.pins.length);
  if (cmp != 0) return cmp;
  for (var i = 0; i < a.pins.length; i++) {
    cmp = a.pins[i].y.compareTo(b.pins[i].y);
    if (cmp != 0) return cmp;
    cmp = a.pins[i].x.compareTo(b.pins[i].x);
    if (cmp != 0) return cmp;
  }
  return a.polarityKnown == b.polarityKnown ? 0 : (a.polarityKnown ? -1 : 1);
}

int _compareOrthoSegments(OrthoSegment a, OrthoSegment b) {
  var cmp = a.axis.index.compareTo(b.axis.index);
  if (cmp != 0) return cmp;
  cmp = a.perp.compareTo(b.perp);
  if (cmp != 0) return cmp;
  cmp = a.start.compareTo(b.start);
  if (cmp != 0) return cmp;
  return a.end.compareTo(b.end);
}

int _compareWarnings(VisionWarning a, VisionWarning b) {
  var cmp = a.code.index.compareTo(b.code.index);
  if (cmp != 0) return cmp;
  cmp = a.partIds.join(',').compareTo(b.partIds.join(','));
  if (cmp != 0) return cmp;
  if (a.box == null && b.box == null) return 0;
  if (a.box == null) return -1;
  if (b.box == null) return 1;
  return compareBoxes(a.box!, b.box!);
}

PartType _mapPartType(DetectedComponentKind kind) {
  return switch (kind) {
    DetectedComponentKind.resistor => PartType.r,
    DetectedComponentKind.voltageSource => PartType.v,
    DetectedComponentKind.currentSource => PartType.i,
    DetectedComponentKind.dependentVoltageSource => PartType.vcvs,
    DetectedComponentKind.dependentCurrentSource => PartType.vccs,
    DetectedComponentKind.ground => PartType.gnd,
    DetectedComponentKind.unsupported => throw StateError(
        'Unsupported component has no PartType.',
      ),
  };
}

String _idPrefix(PartType type) {
  return switch (type) {
    PartType.r => 'R',
    PartType.v => 'V',
    PartType.i => 'I',
    PartType.vcvs => 'E',
    PartType.vccs => 'G',
    PartType.ccvs => 'H',
    PartType.cccs => 'F',
    PartType.opamp => 'U',
    PartType.c => 'C',
    PartType.l => 'L',
    PartType.gnd => 'GND',
  };
}

class _TwoPinSpan {
  const _TwoPinSpan({
    required this.axis,
    required this.perp,
    required this.lo,
    required this.hi,
    required this.minPerp,
    required this.maxPerp,
  });

  final Axis axis;
  final double perp;
  final double lo;
  final double hi;
  final double minPerp;
  final double maxPerp;
}

_TwoPinSpan _spanOfComponent(DetectedComponent comp) {
  final a = comp.pins[0];
  final b = comp.pins[1];
  if ((a.x - b.x).abs() >= (a.y - b.y).abs()) {
    return _TwoPinSpan(
      axis: Axis.horizontal,
      perp: (a.y + b.y) / 2.0,
      lo: math.min(a.x, b.x),
      hi: math.max(a.x, b.x),
      minPerp: math.min(a.y, b.y),
      maxPerp: math.max(a.y, b.y),
    );
  }
  return _TwoPinSpan(
    axis: Axis.vertical,
    perp: (a.x + b.x) / 2.0,
    lo: math.min(a.y, b.y),
    hi: math.max(a.y, b.y),
    minPerp: math.min(a.x, b.x),
    maxPerp: math.max(a.x, b.x),
  );
}

bool _gapCrossesComponent(
  Axis axis,
  double perp,
  double gapStart,
  double gapEnd,
  List<_TwoPinSpan> spans,
  double perpTol,
) {
  if (gapEnd <= gapStart + _eps) {
    return false;
  }
  for (final span in spans) {
    if (span.axis == axis) {
      if (perp < span.minPerp - perpTol || perp > span.maxPerp + perpTol) {
        continue;
      }
      // Gap interval overlaps component pin span strictly.
      if (gapStart < span.hi - _eps && gapEnd > span.lo + _eps) {
        return true;
      }
    } else {
      // Check perpendicular component centered across the gap.
      if (span.perp > gapStart + _eps &&
          span.perp < gapEnd - _eps &&
          perp >= span.lo - _eps &&
          perp <= span.hi + _eps) {
        return true;
      }
    }
  }
  return false;
}

List<OrthoSegment> _mergeCollinear(
  List<OrthoSegment> segments, {
  required Axis axis,
  required double maxGap,
  required double offsetTol,
  required List<_TwoPinSpan> spans,
}) {
  final filtered = segments.where((s) => s.axis == axis).toList()
    ..sort(_compareOrthoSegments);
  if (filtered.isEmpty) {
    return const [];
  }

  // Group into collinear bands by perpendicular coordinate.
  final groups = <List<OrthoSegment>>[];
  var groupAnchor = filtered.first.perp;
  var currentGroup = <OrthoSegment>[filtered.first];
  for (var i = 1; i < filtered.length; i++) {
    final seg = filtered[i];
    if ((seg.perp - groupAnchor).abs() <= offsetTol) {
      currentGroup.add(seg);
    } else {
      groups.add(currentGroup);
      groupAnchor = seg.perp;
      currentGroup = [seg];
    }
  }
  groups.add(currentGroup);

  final merged = <OrthoSegment>[];
  for (final group in groups) {
    group.sort((a, b) {
      var cmp = a.start.compareTo(b.start);
      if (cmp != 0) return cmp;
      return a.end.compareTo(b.end);
    });

    var curStart = group.first.start;
    var curEnd = group.first.end;
    var curLen = math.max(group.first.length, _eps);
    var curPerpWeighted = group.first.perp * curLen;

    for (var i = 1; i < group.length; i++) {
      final next = group[i];
      final gap = next.start - curEnd;
      final curPerp = curPerpWeighted / curLen;
      final canMerge = gap <= maxGap + _eps &&
          !_gapCrossesComponent(
            axis,
            curPerp,
            curEnd,
            next.start,
            spans,
            offsetTol,
          );
      if (canMerge) {
        final nextLen = math.max(next.length, _eps);
        curPerpWeighted += next.perp * nextLen;
        curLen += nextLen;
        if (next.end > curEnd) {
          curEnd = next.end;
        }
      } else {
        merged.add(
          OrthoSegment(axis: axis, perp: curPerp, start: curStart, end: curEnd),
        );
        curStart = next.start;
        curEnd = next.end;
        curLen = math.max(next.length, _eps);
        curPerpWeighted = next.perp * curLen;
      }
    }

    merged.add(
      OrthoSegment(
        axis: axis,
        perp: curPerpWeighted / curLen,
        start: curStart,
        end: curEnd,
      ),
    );
  }

  return merged;
}

List<OrthoSegment> _trimSegmentsAcrossComponents(
  List<OrthoSegment> segments,
  List<_TwoPinSpan> spans,
  double perpTol,
) {
  var current = segments;
  for (final span in spans) {
    final next = <OrthoSegment>[];
    for (final seg in current) {
      if (seg.axis != span.axis ||
          seg.perp < span.minPerp - perpTol ||
          seg.perp > span.maxPerp + perpTol) {
        next.add(seg);
        continue;
      }
      // Remove the open interval (span.lo, span.hi).
      if (seg.end <= span.lo + _eps || seg.start >= span.hi - _eps) {
        next.add(seg);
        continue;
      }
      if (seg.start < span.lo - _eps) {
        next.add(seg.withRange(seg.start, span.lo));
      }
      if (seg.end > span.hi + _eps) {
        next.add(seg.withRange(span.hi, seg.end));
      }
    }
    current = next;
  }
  return current.where((s) => s.length > 1e-6).toList();
}

List<OrthoSegment> _closeGaps(
  List<OrthoSegment> segments, {
  required List<PixelPoint> pins,
  required List<_TwoPinSpan> spans,
  required double maxGap,
  required double pinPerpTol,
}) {
  if (segments.isEmpty || maxGap <= 0.0) {
    return segments;
  }

  final horizontal = segments.where((s) => s.axis == Axis.horizontal).toList();
  final vertical = segments.where((s) => s.axis == Axis.vertical).toList();

  double findExtension({required OrthoSegment seg, required bool isStart}) {
    final endpoint = isStart ? seg.start : seg.end;
    final opposite = seg.axis == Axis.horizontal ? vertical : horizontal;

    double? bestTarget;
    double bestDist = double.infinity;
    var bestIsPin = false;

    void consider(double target, {required bool isPin}) {
      final delta = isStart ? endpoint - target : target - endpoint;
      if (delta < -_eps || delta > maxGap + _eps) {
        return;
      }
      final dist = delta < 0.0 ? 0.0 : delta;
      final gapLo = isStart ? target : endpoint;
      final gapHi = isStart ? endpoint : target;
      // Do not extend across/into a component body.
      if (_gapCrossesComponent(
        seg.axis,
        seg.perp,
        gapLo,
        gapHi,
        spans,
        pinPerpTol,
      )) {
        return;
      }
      final better = dist < bestDist - _eps ||
          ((dist - bestDist).abs() <= _eps && isPin && !bestIsPin);
      if (better) {
        bestDist = dist;
        bestTarget = target;
        bestIsPin = isPin;
      }
    }

    // 1. Pins along the segment's direction.
    for (final pin in pins) {
      final pinPerp = seg.axis == Axis.horizontal ? pin.y : pin.x;
      final pinAlong = seg.axis == Axis.horizontal ? pin.x : pin.y;
      if ((pinPerp - seg.perp).abs() <= pinPerpTol) {
        consider(pinAlong, isPin: true);
      }
    }

    // 2. Perpendicular segments (allowing both legs of an L-corner to meet).
    for (final other in opposite) {
      if (seg.perp >= other.start - maxGap - _eps &&
          seg.perp <= other.end + maxGap + _eps) {
        consider(other.perp, isPin: false);
      }
    }

    return bestTarget ?? endpoint;
  }

  // Compute all extensions against the original segments for order independence.
  return [
    for (final seg in segments)
      seg.withRange(
        findExtension(seg: seg, isStart: true),
        findExtension(seg: seg, isStart: false),
      ),
  ];
}

List<SnappedSegment> _snapAndMergeSegments(
  List<OrthoSegment> segments,
  SnapAxisMap snapX,
  SnapAxisMap snapY,
) {
  final snapped = <SnappedSegment>[];
  for (final seg in segments) {
    if (seg.axis == Axis.horizontal) {
      final y = snapY.snap(seg.perp);
      final x1 = snapX.snap(seg.start);
      final x2 = snapX.snap(seg.end);
      final lo = math.min(x1, x2);
      final hi = math.max(x1, x2);
      if (hi > lo) {
        snapped.add(
          SnappedSegment(
            axis: Axis.horizontal,
            perp: y,
            start: lo,
            end: hi,
            origPerp: seg.perp,
          ),
        );
      }
    } else {
      final x = snapX.snap(seg.perp);
      final y1 = snapY.snap(seg.start);
      final y2 = snapY.snap(seg.end);
      final lo = math.min(y1, y2);
      final hi = math.max(y1, y2);
      if (hi > lo) {
        snapped.add(
          SnappedSegment(
            axis: Axis.vertical,
            perp: x,
            start: lo,
            end: hi,
            origPerp: seg.perp,
          ),
        );
      }
    }
  }

  snapped.sort((a, b) {
    var cmp = a.axis.index.compareTo(b.axis.index);
    if (cmp != 0) return cmp;
    cmp = a.perp.compareTo(b.perp);
    if (cmp != 0) return cmp;
    cmp = a.start.compareTo(b.start);
    if (cmp != 0) return cmp;
    return a.end.compareTo(b.end);
  });

  final merged = <SnappedSegment>[];
  for (final seg in snapped) {
    if (merged.isEmpty) {
      merged.add(seg);
      continue;
    }
    final prev = merged.last;
    if (prev.axis == seg.axis &&
        prev.perp == seg.perp &&
        seg.start <= prev.end) {
      merged[merged.length - 1] = SnappedSegment(
        axis: prev.axis,
        perp: prev.perp,
        start: prev.start,
        end: math.max(prev.end, seg.end),
        origPerp: (prev.origPerp + seg.origPerp) / 2.0,
      );
    } else {
      merged.add(seg);
    }
  }
  return merged;
}

bool _pointOnSnappedSegment(GridPoint pt, SnappedSegment seg) {
  if (seg.axis == Axis.horizontal) {
    return pt.y == seg.perp && pt.x >= seg.start && pt.x <= seg.end;
  }
  return pt.x == seg.perp && pt.y >= seg.start && pt.y <= seg.end;
}

class _AcceptedPartDraft {
  const _AcceptedPartDraft({
    required this.component,
    required this.type,
    required this.snappedPins,
  });

  final DetectedComponent component;
  final PartType type;
  final List<GridPoint> snappedPins;
}

/// Converts raw vision detections into a deterministic v2 [Schematic].
VisionResult buildSchematic(VisionInput input, {VisionConfig? config}) {
  final cfg = config ?? VisionConfig();
  final warnings = <VisionWarning>[];

  // Step 1: Drop detections below minScore, run NMS on components.
  final scoredComponents = <DetectedComponent>[];
  for (final comp in input.components) {
    if (comp.score < cfg.minScore) {
      warnings.add(
        VisionWarning(code: VisionWarningCode.lowScoreDropped, box: comp.box),
      );
    } else {
      scoredComponents.add(comp);
    }
  }
  scoredComponents.sort(_compareComponentsForNms);

  final keptComponents = <DetectedComponent>[];
  for (final candidate in scoredComponents) {
    var suppressed = false;
    for (final kept in keptComponents) {
      if (candidate.box.iou(kept.box) > cfg.nmsIouThreshold) {
        suppressed = true;
        break;
      }
    }
    if (!suppressed) {
      keptComponents.add(candidate);
    }
  }

  final acceptedComponents = <DetectedComponent>[];
  final twoPinDistances = <double>[];
  for (final comp in keptComponents) {
    if (comp.kind == DetectedComponentKind.unsupported) {
      warnings.add(
        VisionWarning(code: VisionWarningCode.unsupported, box: comp.box),
      );
      continue;
    }
    acceptedComponents.add(comp);
    if (comp.pins.length == 2) {
      twoPinDistances.add(distance(comp.pins[0], comp.pins[1]));
    }
  }

  final scoredSegments = <DetectedSegment>[];
  for (final seg in input.segments) {
    if (seg.score < cfg.minScore) {
      warnings.add(
        VisionWarning(
          code: VisionWarningCode.lowScoreDropped,
          box: boxOfPoints([seg.p1, seg.p2]),
        ),
      );
    } else {
      scoredSegments.add(seg);
    }
  }

  final junctions = <DetectedJunction>[];
  for (final j in input.junctions) {
    if (j.score < cfg.minScore) {
      warnings.add(
        VisionWarning(
          code: VisionWarningCode.lowScoreDropped,
          box: boxOfPoints([j.point]),
        ),
      );
    } else {
      junctions.add(j);
    }
  }

  // Compute characteristic pin spacing L.
  final hasValidScale = twoPinDistances.isNotEmpty;
  final scaleL = hasValidScale ? computeMedian(twoPinDistances) : 0.0;
  if (!hasValidScale || scaleL <= _eps) {
    warnings.add(VisionWarning(code: VisionWarningCode.noComponents));
    warnings.sort(_compareWarnings);
    return VisionResult(
      schematic: Schematic(
        version: 2,
        parts: const [],
        wires: const [],
        queries: const [],
      ),
      sourceBoxes: const {},
      warnings: warnings,
    );
  }

  final mergeGap = cfg.mergeGapRatio * scaleL;
  final closeGap = cfg.closeGapRatio * scaleL;
  final snapSpan = cfg.snapClusterRatio * scaleL;
  final cellSize = cfg.gridCellRatio * scaleL;
  final junctionTol = cfg.junctionMatchRatio * scaleL;
  final offsetTol = cfg.collinearOffsetRatio * scaleL;

  // Step 2: Snap near-orthogonal segments to exact H/V; drop diagonals.
  final orthoSegments = <OrthoSegment>[];
  for (final seg in scoredSegments) {
    final dx = seg.p2.x - seg.p1.x;
    final dy = seg.p2.y - seg.p1.y;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len <= _eps) {
      continue;
    }
    final angleFromH = math.atan2(dy.abs(), dx.abs()) * 180.0 / math.pi;
    if (angleFromH <= cfg.maxOrthoAngleDegrees + _eps) {
      final midY = (seg.p1.y + seg.p2.y) / 2.0;
      orthoSegments.add(
        OrthoSegment(
          axis: Axis.horizontal,
          perp: midY,
          start: math.min(seg.p1.x, seg.p2.x),
          end: math.max(seg.p1.x, seg.p2.x),
        ),
      );
    } else if (90.0 - angleFromH <= cfg.maxOrthoAngleDegrees + _eps) {
      final midX = (seg.p1.x + seg.p2.x) / 2.0;
      orthoSegments.add(
        OrthoSegment(
          axis: Axis.vertical,
          perp: midX,
          start: math.min(seg.p1.y, seg.p2.y),
          end: math.max(seg.p1.y, seg.p2.y),
        ),
      );
    } else {
      warnings.add(
        VisionWarning(
          code: VisionWarningCode.diagonalSegment,
          box: boxOfPoints([seg.p1, seg.p2]),
        ),
      );
    }
  }

  final twoPinSpans = [
    for (final comp in acceptedComponents)
      if (comp.pins.length == 2) _spanOfComponent(comp),
  ];
  final allPins = [for (final comp in acceptedComponents) ...comp.pins];

  // Step 3: Merge collinear fragments whose gap <= 0.25 L (not across a component).
  final mergedSegments = <OrthoSegment>[
    ..._mergeCollinear(
      orthoSegments,
      axis: Axis.horizontal,
      maxGap: mergeGap,
      offsetTol: offsetTol,
      spans: twoPinSpans,
    ),
    ..._mergeCollinear(
      orthoSegments,
      axis: Axis.vertical,
      maxGap: mergeGap,
      offsetTol: offsetTol,
      spans: twoPinSpans,
    ),
  ];

  // Step 4: Remove segment parts lying between the two pins of a component.
  final trimmedSegments = _trimSegmentsAcrossComponents(
    mergedSegments,
    twoPinSpans,
    offsetTol,
  );

  // Step 5: Close gaps up to 0.35 L toward pins or perpendicular segments.
  final closedSegments = _closeGaps(
    trimmedSegments,
    pins: allPins,
    spans: twoPinSpans,
    maxGap: closeGap,
    pinPerpTol: snapSpan,
  );

  // Step 6: Cluster all x and y coordinates and snap to strictly increasing grid.
  final allX = <double>[
    for (final pin in allPins) pin.x,
    for (final seg in closedSegments) ...[seg.p1.x, seg.p2.x],
    for (final j in junctions) j.point.x,
  ];
  final allY = <double>[
    for (final pin in allPins) pin.y,
    for (final seg in closedSegments) ...[seg.p1.y, seg.p2.y],
    for (final j in junctions) j.point.y,
  ];
  final snapX = buildSnapAxisMap(allX, maxSpan: snapSpan, cellSize: cellSize);
  final snapY = buildSnapAxisMap(allY, maxSpan: snapSpan, cellSize: cellSize);

  final snappedSegments = _snapAndMergeSegments(closedSegments, snapX, snapY);

  // Step 8: Snap component pins and drop degenerate two-pin components.
  final partDrafts = <_AcceptedPartDraft>[];
  for (final comp in acceptedComponents) {
    final snappedPins = [
      for (final p in comp.pins) GridPoint(snapX.snap(p.x), snapY.snap(p.y)),
    ];
    if (snappedPins.length == 2 && snappedPins[0] == snappedPins[1]) {
      warnings.add(
        VisionWarning(
          code: VisionWarningCode.degenerateComponent,
          box: comp.box,
        ),
      );
      continue;
    }
    partDrafts.add(
      _AcceptedPartDraft(
        component: comp,
        type: _mapPartType(comp.kind),
        snappedPins: snappedPins,
      ),
    );
  }

  // Step 7: Check crossings against junctions; insert vertices only when matched.
  final usedJunctionIndices = <int>{};
  final splitCoords = List<Set<int>>.generate(
    snappedSegments.length,
    (_) => <int>{},
  );

  for (var i = 0; i < snappedSegments.length; i++) {
    final h = snappedSegments[i];
    if (h.axis != Axis.horizontal) continue;
    for (var j = 0; j < snappedSegments.length; j++) {
      final v = snappedSegments[j];
      if (v.axis != Axis.vertical) continue;
      if (h.start < v.perp &&
          v.perp < h.end &&
          v.start < h.perp &&
          h.perp < v.end) {
        final crossPoint = PixelPoint(v.origPerp, h.origPerp);
        var matchedAny = false;
        for (var k = 0; k < junctions.length; k++) {
          if (distance(junctions[k].point, crossPoint) <= junctionTol + _eps) {
            usedJunctionIndices.add(k);
            matchedAny = true;
          }
        }
        if (matchedAny) {
          splitCoords[i].add(v.perp);
          splitCoords[j].add(h.perp);
        } else {
          warnings.add(
            VisionWarning(
              code: VisionWarningCode.unconnectedCrossing,
              box: boxOfPoints([crossPoint]),
            ),
          );
        }
      }
    }
  }

  // Also treat junctions located at T-junctions or >= 3-way nodes as used.
  final degree = <GridPoint, int>{};
  for (final seg in snappedSegments) {
    final a = seg.axis == Axis.horizontal
        ? GridPoint(seg.start, seg.perp)
        : GridPoint(seg.perp, seg.start);
    final b = seg.axis == Axis.horizontal
        ? GridPoint(seg.end, seg.perp)
        : GridPoint(seg.perp, seg.end);
    degree[a] = (degree[a] ?? 0) + 1;
    degree[b] = (degree[b] ?? 0) + 1;
  }
  for (final draft in partDrafts) {
    for (final pin in draft.snappedPins) {
      degree[pin] = (degree[pin] ?? 0) + 1;
    }
  }
  final allRegisteredPoints = degree.keys.toList();
  for (final pt in allRegisteredPoints) {
    for (final seg in snappedSegments) {
      final isInterior = seg.axis == Axis.horizontal
          ? pt.y == seg.perp && pt.x > seg.start && pt.x < seg.end
          : pt.x == seg.perp && pt.y > seg.start && pt.y < seg.end;
      if (isInterior) {
        degree[pt] = (degree[pt] ?? 0) + 2;
      }
    }
  }
  for (var k = 0; k < junctions.length; k++) {
    if (usedJunctionIndices.contains(k)) continue;
    final snappedJ = GridPoint(
      snapX.snap(junctions[k].point.x),
      snapY.snap(junctions[k].point.y),
    );
    if ((degree[snappedJ] ?? 0) >= 3) {
      usedJunctionIndices.add(k);
    } else {
      warnings.add(
        VisionWarning(
          code: VisionWarningCode.unusedJunction,
          box: boxOfPoints([junctions[k].point]),
        ),
      );
    }
  }

  // Build final wire polylines deterministically.
  final wires = <List<GridPoint>>[];
  for (var i = 0; i < snappedSegments.length; i++) {
    final seg = snappedSegments[i];
    final splits = splitCoords[i].toList()..sort();
    final coords = [seg.start, ...splits, seg.end];
    final wire = <GridPoint>[
      for (final c in coords)
        seg.axis == Axis.horizontal
            ? GridPoint(c, seg.perp)
            : GridPoint(seg.perp, c),
    ];
    wires.add(wire);
  }
  wires.sort((a, b) {
    var cmp = a.first.y.compareTo(b.first.y);
    if (cmp != 0) return cmp;
    cmp = a.first.x.compareTo(b.first.x);
    if (cmp != 0) return cmp;
    cmp = a.last.y.compareTo(b.last.y);
    if (cmp != 0) return cmp;
    cmp = a.last.x.compareTo(b.last.x);
    if (cmp != 0) return cmp;
    return a.length.compareTo(b.length);
  });

  // Sort parts deterministically by box center (y, then x) and assign IDs.
  partDrafts.sort((a, b) {
    var cmp = compareBoxes(a.component.box, b.component.box);
    if (cmp != 0) return cmp;
    cmp = a.type.index.compareTo(b.type.index);
    if (cmp != 0) return cmp;
    return b.component.score.compareTo(a.component.score);
  });

  final counts = <PartType, int>{};
  final parts = <SchematicPart>[];
  final sourceBoxes = <String, PixelBox>{};
  final pinUseCount = <GridPoint, int>{};
  for (final draft in partDrafts) {
    for (final pin in draft.snappedPins) {
      pinUseCount[pin] = (pinUseCount[pin] ?? 0) + 1;
    }
  }

  for (final draft in partDrafts) {
    final nextNum = (counts[draft.type] ?? 0) + 1;
    counts[draft.type] = nextNum;
    final id = '${_idPrefix(draft.type)}$nextNum';
    final part = SchematicPart(
      id: id,
      type: draft.type,
      pins: draft.snappedPins,
      value: null,
      control: null,
      confidence: draft.component.score,
    );
    parts.add(part);
    sourceBoxes[id] = draft.component.box;

    if (!draft.component.polarityKnown) {
      warnings.add(
        VisionWarning(
          code: VisionWarningCode.polarityUnknown,
          partIds: [id],
          box: draft.component.box,
        ),
      );
    }
    if (draft.type.controlKind != ControlKind.none) {
      warnings.add(
        VisionWarning(
          code: VisionWarningCode.controlKindUnknown,
          partIds: [id],
          box: draft.component.box,
        ),
      );
    }

    var hasDangling = false;
    for (final pin in draft.snappedPins) {
      final sharedWithPart = (pinUseCount[pin] ?? 0) > 1;
      final touchesWire = snappedSegments.any(
        (seg) => _pointOnSnappedSegment(pin, seg),
      );
      if (!sharedWithPart && !touchesWire) {
        hasDangling = true;
        break;
      }
    }
    if (hasDangling) {
      warnings.add(
        VisionWarning(
          code: VisionWarningCode.danglingPin,
          partIds: [id],
          box: draft.component.box,
        ),
      );
    }
  }

  // Never invent a ground node.
  if (!parts.any((p) => p.type == PartType.gnd)) {
    warnings.add(VisionWarning(code: VisionWarningCode.noGround));
  }

  warnings.sort(_compareWarnings);

  return VisionResult(
    schematic: Schematic(
      version: 2,
      parts: parts,
      wires: wires,
      queries: const [],
    ),
    sourceBoxes: sourceBoxes,
    warnings: warnings,
  );
}
