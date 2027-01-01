import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';

/// Current phasor flowing through an atomic wire segment from [from] to [to].
///
/// The endpoints `(from, to)` stay strictly consistent with the stored segment
/// orientation `(u → v)`; [current] carries the exact complex value in that
/// direction so KCL holds literally at every junction.
class ComplexWireSegmentCurrent {
  const ComplexWireSegmentCurrent({
    required this.from,
    required this.to,
    required this.current,
  });

  final GridPoint from;
  final GridPoint to;
  final Complex current;

  bool get isZero => current.abs <= 1e-9;
}

/// Derives exact complex phasor currents on bridge wire segments via KCL over
/// the schematic's connectivity graph, reusing the exact same Tarjan bridge
/// decomposition and op-amp `inp`/`inn` exclusion rules as [WireCurrents].
class ComplexWireCurrents {
  ComplexWireCurrents._({
    required this._edgeCurrents,
    required this._seriesElements,
    required this._allPoints,
  });

  final Map<_AtomicEdgeKey, ComplexWireSegmentCurrent?> _edgeCurrents;
  final Map<_AtomicEdgeKey, SeriesWireElement?> _seriesElements;
  final List<GridPoint> _allPoints;

  factory ComplexWireCurrents.compute({
    required Schematic schematic,
    required ConversionResult conversion,
    required AcSolution solution,
  }) {
    final nodeOfPoint = conversion.nodeOfPoint;
    final groundName = conversion.netlist.ground;

    final pointToId = <GridPoint, int>{};
    final idToPoint = <GridPoint>[];
    int registerPoint(GridPoint pt) {
      return pointToId.putIfAbsent(pt, () {
        final id = idToPoint.length;
        idToPoint.add(pt);
        return id;
      });
    }

    for (final part in schematic.parts) {
      for (final pin in part.pins) {
        registerPoint(pin);
      }
    }
    for (final wire in schematic.wires) {
      for (final pt in wire) {
        registerPoint(pt);
      }
    }

    final groundHubId = idToPoint.length;
    final vertexCount = groundHubId + 1;
    final seenAtomicEdges = <_AtomicEdgeKey>{};
    final edges = <_GraphEdge>[];
    final adj = List<List<_GraphEdge>>.generate(vertexCount, (_) => []);

    void addEdge(int u, int v, _AtomicEdgeKey? key) {
      if (u == v) return;
      final edge = _GraphEdge(id: edges.length, u: u, v: v, key: key);
      edges.add(edge);
      adj[u].add(edge);
      adj[v].add(edge);
    }

    for (final wire in schematic.wires) {
      for (var i = 0; i < wire.length - 1; i++) {
        final a = wire[i];
        final b = wire[i + 1];
        if (a == b || (a.x != b.x && a.y != b.y)) continue;

        final collinear = <GridPoint>[
          for (final pt in idToPoint)
            if (_pointOnSegment(pt, a, b)) pt,
        ]..sort(_comparePoints);

        for (var j = 0; j < collinear.length - 1; j++) {
          final p1 = collinear[j];
          final p2 = collinear[j + 1];
          if (p1 == p2) continue;
          final key = _AtomicEdgeKey(p1, p2);
          if (seenAtomicEdges.add(key)) {
            addEdge(pointToId[p1]!, pointToId[p2]!, key);
          }
        }
      }
    }

    final nonGndPinsAtVertex = List<List<SeriesWireElement>>.generate(
      vertexCount,
      (_) => [],
    );
    for (final part in schematic.parts) {
      if (part.type == PartType.gnd) {
        addEdge(pointToId[part.pins[0]]!, groundHubId, null);
      } else {
        final pinNames = part.type.pinNames;
        for (var i = 0; i < part.pins.length; i++) {
          nonGndPinsAtVertex[pointToId[part.pins[i]]!].add(
            SeriesWireElement(
              elementId: part.id,
              partType: part.type,
              pinName: pinNames[i],
              pinIndex: i,
              elementCurrent: null,
            ),
          );
        }
      }
    }

    final injections = List<Complex>.filled(vertexCount, Complex.zero);
    final failedNodes = <String>{};

    for (final part in schematic.parts) {
      if (part.type == PartType.gnd) continue;
      final current = solution.elementCurrents[part.id];
      if (part.type == PartType.opamp) {
        final pinOut = part.pins[2];
        final nodeOut = nodeOfPoint[pinOut];
        if (current == null || !current.re.isFinite || !current.im.isFinite) {
          if (nodeOut != null) failedNodes.add(nodeOut);
          continue;
        }
        injections[pointToId[pinOut]!] =
            injections[pointToId[pinOut]!] + current;
        continue;
      }
      final pinA = part.pins[0];
      final pinB = part.pins[1];
      final nodeA = nodeOfPoint[pinA];
      final nodeB = nodeOfPoint[pinB];
      if (current == null || !current.re.isFinite || !current.im.isFinite) {
        if (nodeA != null) failedNodes.add(nodeA);
        if (nodeB != null) failedNodes.add(nodeB);
        continue;
      }
      injections[pointToId[pinA]!] = injections[pointToId[pinA]!] - current;
      injections[pointToId[pinB]!] = injections[pointToId[pinB]!] + current;
    }

    final compOf = List<int>.filled(vertexCount, -1);
    final disc = List<int>.filled(vertexCount, -1);
    final low = List<int>.filled(vertexCount, 0);
    final subSum = List<Complex>.filled(vertexCount, Complex.zero);
    final subAbs = List<double>.filled(vertexCount, 0.0);
    final subHasHub = List<bool>.filled(vertexCount, false);
    final compSum = <int, Complex>{};
    final compAbs = <int, double>{};
    final compHasHub = <int, bool>{};
    final bridgeParentEdge = <_GraphEdge>[];
    final isBridge = List<bool>.filled(edges.length, false);
    var timer = 0;
    var nextComp = 0;

    void dfs(int u, int? parentEdgeId, int compId) {
      compOf[u] = compId;
      disc[u] = low[u] = timer++;
      var sum = injections[u];
      var absSum = injections[u].abs;
      var hasHub = u == groundHubId;

      for (final edge in adj[u]) {
        if (edge.id == parentEdgeId) continue;
        final v = edge.u == u ? edge.v : edge.u;
        if (disc[v] == -1) {
          dfs(v, edge.id, compId);
          sum = sum + subSum[v];
          absSum += subAbs[v];
          if (subHasHub[v]) hasHub = true;
          low[u] = math.min(low[u], low[v]);
          if (low[v] > disc[u]) {
            isBridge[edge.id] = true;
            bridgeParentEdge.add(edge);
          }
        } else {
          low[u] = math.min(low[u], disc[v]);
        }
      }

      subSum[u] = sum;
      subAbs[u] = absSum;
      subHasHub[u] = hasHub;
    }

    for (var v = 0; v < vertexCount; v++) {
      if (disc[v] != -1) continue;
      final compId = nextComp++;
      dfs(v, null, compId);
      compSum[compId] = subSum[v];
      compAbs[compId] = subAbs[v];
      compHasHub[compId] = subHasHub[v];
    }

    final nodeComp = <String, int>{};
    for (final entry in nodeOfPoint.entries) {
      final node = entry.value;
      final vId = pointToId[entry.key];
      if (vId == null) continue;
      final cId = compOf[vId];
      final existing = nodeComp[node];
      if (existing == null) {
        nodeComp[node] = cId;
      } else if (existing != cId) {
        failedNodes.add(node);
      }
      if (node == groundName && cId != compOf[groundHubId]) {
        failedNodes.add(node);
      }
    }

    final badComps = <int>{};
    for (var cId = 0; cId < nextComp; cId++) {
      if (compHasHub[cId] == true) continue;
      final sum = compSum[cId] ?? Complex.zero;
      final absRef = compAbs[cId] ?? 0.0;
      final tol = 1e-9 + 1e-6 * absRef;
      if (sum.abs > tol) {
        badComps.add(cId);
      }
    }

    final result = <_AtomicEdgeKey, ComplexWireSegmentCurrent?>{};
    final seriesResult = <_AtomicEdgeKey, SeriesWireElement?>{};
    for (final key in seenAtomicEdges) {
      result[key] = null;
      seriesResult[key] = null;
    }

    final hasOpamp = schematic.parts.any((p) => p.type == PartType.opamp);

    ({List<SeriesWireElement> pins, bool hasHub}) collectPinsOnSide(
      int startVertex,
      int blockedEdgeId,
    ) {
      final visited = <int>{startVertex};
      final stack = <int>[startVertex];
      final found = <SeriesWireElement>[];
      var hasHub = false;
      while (stack.isNotEmpty) {
        final curr = stack.removeLast();
        if (curr == groundHubId) {
          hasHub = true;
          if (hasOpamp) return (pins: found, hasHub: true);
        }
        found.addAll(nonGndPinsAtVertex[curr]);
        if (found.length > 1) return (pins: found, hasHub: hasHub);
        for (final e in adj[curr]) {
          if (e.id == blockedEdgeId) continue;
          final next = e.u == curr ? e.v : e.u;
          if (visited.add(next)) {
            stack.add(next);
          }
        }
      }
      return (pins: found, hasHub: hasHub);
    }

    bool isOpampInput(SeriesWireElement e) =>
        e.partType == PartType.opamp && e.pinIndex != 2;

    for (final edge in bridgeParentEdge) {
      final key = edge.key;
      if (key == null || !isBridge[edge.id]) continue;

      final pU = idToPoint[edge.u];
      final nodeName = nodeOfPoint[pU] ?? nodeOfPoint[idToPoint[edge.v]];
      final compId = compOf[edge.u];
      if (badComps.contains(compId)) continue;
      if (nodeName != null && failedNodes.contains(nodeName)) continue;

      final sideU = collectPinsOnSide(edge.u, edge.id);
      final sideUEligible =
          (!hasOpamp || !sideU.hasHub) &&
          sideU.pins.length == 1 &&
          !isOpampInput(sideU.pins.first);
      if (sideUEligible) {
        seriesResult[key] = sideU.pins.first;
      } else {
        final sideV = collectPinsOnSide(edge.v, edge.id);
        final sideVEligible =
            (!hasOpamp || !sideV.hasHub) &&
            sideV.pins.length == 1 &&
            !isOpampInput(sideV.pins.first);
        if (sideVEligible) {
          seriesResult[key] = sideV.pins.first;
        }
      }

      final childId = disc[edge.u] < disc[edge.v] ? edge.v : edge.u;

      // Compute current flowing from childId to parentId.
      final Complex childToParent;
      if (!subHasHub[childId]) {
        childToParent = subSum[childId];
      } else {
        childToParent = (compSum[compId] ?? Complex.zero) - subSum[childId];
      }

      // Express strictly in stored segment orientation (edge.u -> edge.v).
      final fromPt = idToPoint[edge.u];
      final toPt = idToPoint[edge.v];
      final oriented = edge.u == childId ? childToParent : -childToParent;
      final cleaned = oriented.abs <= 1e-9 ? Complex.zero : oriented;
      result[key] = ComplexWireSegmentCurrent(
        from: fromPt,
        to: toPt,
        current: cleaned,
      );
    }

    return ComplexWireCurrents._(
      edgeCurrents: result,
      seriesElements: seriesResult,
      allPoints: idToPoint,
    );
  }

  Iterable<ComplexWireSegmentCurrent> get segments sync* {
    for (final v in _edgeCurrents.values) {
      if (v != null) yield v;
    }
  }

  SeriesWireElement? seriesElementForSegment(GridPoint a, GridPoint b) {
    if (a == b) return null;
    return _seriesElements[_AtomicEdgeKey(a, b)];
  }

  SeriesWireElement? seriesElementAtPointOnSegment(
    GridPoint segA,
    GridPoint segB,
    double gx,
    double gy,
  ) {
    final pair = _atomicPairAtPoint(segA, segB, gx, gy);
    if (pair == null) return null;
    return seriesElementForSegment(pair.$1, pair.$2);
  }

  ComplexWireSegmentCurrent? currentForSegment(GridPoint a, GridPoint b) {
    if (a == b) return null;
    return _edgeCurrents[_AtomicEdgeKey(a, b)];
  }

  ComplexWireSegmentCurrent? currentAtPointOnSegment(
    GridPoint segA,
    GridPoint segB,
    double gx,
    double gy,
  ) {
    final pair = _atomicPairAtPoint(segA, segB, gx, gy);
    if (pair == null) return null;
    return currentForSegment(pair.$1, pair.$2);
  }

  (GridPoint, GridPoint)? _atomicPairAtPoint(
    GridPoint segA,
    GridPoint segB,
    double gx,
    double gy,
  ) {
    if (segA == segB || (segA.x != segB.x && segA.y != segB.y)) return null;
    final collinear = <GridPoint>[
      for (final pt in _allPoints)
        if (_pointOnSegment(pt, segA, segB)) pt,
    ]..sort(_comparePoints);
    if (collinear.length < 2) return null;

    final isHorizontal = segA.y == segB.y;
    final t = isHorizontal ? gx : gy;
    var bestIdx = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < collinear.length - 1; i++) {
      final p0 = collinear[i];
      final p1 = collinear[i + 1];
      final t0 = (isHorizontal ? p0.x : p0.y).toDouble();
      final t1 = (isHorizontal ? p1.x : p1.y).toDouble();
      if (t >= t0 - 1e-6 && t <= t1 + 1e-6) {
        return (p0, p1);
      }
      final dist = math.min((t - t0).abs(), (t - t1).abs());
      if (dist < bestDist) {
        bestDist = dist;
        bestIdx = i;
      }
    }
    return (collinear[bestIdx], collinear[bestIdx + 1]);
  }
}

/// Top-level convenience wrapper for computing complex phasor wire currents.
ComplexWireCurrents computeComplexWireCurrents({
  required Schematic schematic,
  required ConversionResult conversion,
  required AcSolution solution,
}) => ComplexWireCurrents.compute(
  schematic: schematic,
  conversion: conversion,
  solution: solution,
);
/// Current flowing through an atomic wire segment from [from] to [to].
///
/// Normalized so [current] is always `>= 0` (arrow points from [from] to [to]).
class WireSegmentCurrent {
  const WireSegmentCurrent({
    required this.from,
    required this.to,
    required this.current,
  });

  final GridPoint from;
  final GridPoint to;
  final double current;
}

/// Undirected edge key between two adjacent grid points on the atomic wire graph.
class _AtomicEdgeKey {
  _AtomicEdgeKey(GridPoint p1, GridPoint p2)
    : a = _comparePoints(p1, p2) <= 0 ? p1 : p2,
      b = _comparePoints(p1, p2) <= 0 ? p2 : p1;

  final GridPoint a;
  final GridPoint b;

  @override
  bool operator ==(Object other) =>
      other is _AtomicEdgeKey && other.a == a && other.b == b;

  @override
  int get hashCode => Object.hash(a, b);
}

int _comparePoints(GridPoint a, GridPoint b) {
  final byY = a.y.compareTo(b.y);
  if (byY != 0) return byY;
  return a.x.compareTo(b.x);
}

bool _pointOnSegment(GridPoint pt, GridPoint a, GridPoint b) {
  if (a.y == b.y && pt.y == a.y) {
    final lo = math.min(a.x, b.x);
    final hi = math.max(a.x, b.x);
    return pt.x >= lo && pt.x <= hi;
  }
  if (a.x == b.x && pt.x == a.x) {
    final lo = math.min(a.y, b.y);
    final hi = math.max(a.y, b.y);
    return pt.y >= lo && pt.y <= hi;
  }
  return false;
}

class _GraphEdge {
  _GraphEdge({required this.id, required this.u, required this.v, this.key});

  final int id;
  final int u;
  final int v;
  final _AtomicEdgeKey? key;
}

/// Describes the single non-GND part pin connected on one side of a bridge
/// wire segment when that segment is strictly in series with one element.
class SeriesWireElement {
  const SeriesWireElement({
    required this.elementId,
    required this.partType,
    required this.pinName,
    required this.pinIndex,
    required this.elementCurrent,
  });

  final String elementId;
  final PartType partType;
  final String pinName;
  final int pinIndex;
  final double? elementCurrent;
}

/// Derives exact currents on bridge wire segments via KCL over the schematic's
/// connectivity graph (matching `toNetlist` / `SchematicConnectivity`).
///
/// Any segment on a cycle (redundant parallel wire paths, or a path joining
/// two GND symbols through the virtual `groundHub`) returns `null`.
class WireCurrents {
  WireCurrents._({
    required this._edgeCurrents,
    required this._seriesElements,
    required this._allPoints,
  });

  final Map<_AtomicEdgeKey, WireSegmentCurrent?> _edgeCurrents;
  final Map<_AtomicEdgeKey, SeriesWireElement?> _seriesElements;
  final List<GridPoint> _allPoints;

  factory WireCurrents.compute({
    required Schematic schematic,
    required ConversionResult conversion,
    required Solution solution,
  }) {
    final nodeOfPoint = conversion.nodeOfPoint;
    final groundName = conversion.netlist.ground;

    // 1. Register every part pin and every wire vertex (matching toNetlist).
    final pointToId = <GridPoint, int>{};
    final idToPoint = <GridPoint>[];
    int registerPoint(GridPoint pt) {
      return pointToId.putIfAbsent(pt, () {
        final id = idToPoint.length;
        idToPoint.add(pt);
        return id;
      });
    }

    for (final part in schematic.parts) {
      for (final pin in part.pins) {
        registerPoint(pin);
      }
    }
    for (final wire in schematic.wires) {
      for (final pt in wire) {
        registerPoint(pt);
      }
    }

    final groundHubId = idToPoint.length;
    final vertexCount = groundHubId + 1;

    // 2. Split every orthogonal wire segment at every registered point lying
    //    on it (same connectivity rule as SchematicConnectivity), and
    //    deduplicate identical atomic undirected edges.
    final seenAtomicEdges = <_AtomicEdgeKey>{};
    final edges = <_GraphEdge>[];
    final adj = List<List<_GraphEdge>>.generate(vertexCount, (_) => []);

    void addEdge(int u, int v, _AtomicEdgeKey? key) {
      if (u == v) return;
      final edge = _GraphEdge(id: edges.length, u: u, v: v, key: key);
      edges.add(edge);
      adj[u].add(edge);
      adj[v].add(edge);
    }

    for (final wire in schematic.wires) {
      for (var i = 0; i < wire.length - 1; i++) {
        final a = wire[i];
        final b = wire[i + 1];
        if (a == b || (a.x != b.x && a.y != b.y)) continue;

        final collinear = <GridPoint>[
          for (final pt in idToPoint)
            if (_pointOnSegment(pt, a, b)) pt,
        ]..sort(_comparePoints);

        for (var j = 0; j < collinear.length - 1; j++) {
          final p1 = collinear[j];
          final p2 = collinear[j + 1];
          if (p1 == p2) continue;
          final key = _AtomicEdgeKey(p1, p2);
          if (seenAtomicEdges.add(key)) {
            addEdge(pointToId[p1]!, pointToId[p2]!, key);
          }
        }
      }
    }

    // 3. Connect every GND pin to the single virtual groundHub vertex.
    //    Also track non-GND part pins per vertex for series-element detection.
    final nonGndPinsAtVertex = List<List<SeriesWireElement>>.generate(
      vertexCount,
      (_) => [],
    );
    for (final part in schematic.parts) {
      if (part.type == PartType.gnd) {
        addEdge(pointToId[part.pins[0]]!, groundHubId, null);
      } else {
        final pinNames = part.type.pinNames;
        final current = solution.elementCurrents[part.id];
        for (var i = 0; i < part.pins.length; i++) {
          nonGndPinsAtVertex[pointToId[part.pins[i]]!].add(
            SeriesWireElement(
              elementId: part.id,
              partType: part.type,
              pinName: pinNames[i],
              pinIndex: i,
              elementCurrent: current,
            ),
          );
        }
      }
    }

    // 4. Compute current injections into the wire graph:
    //    Per mna.dart, positive I flows from pin a (pins[0]) to pin b (pins[1])
    //    through the element, so the element injects -I at pin a and +I at pin b.
    final injections = List<double>.filled(vertexCount, 0.0);
    final failedNodes = <String>{};

    for (final part in schematic.parts) {
      if (part.type == PartType.gnd) continue;
      final current = solution.elementCurrents[part.id];
      if (part.type == PartType.opamp) {
        final pinOut = part.pins[2];
        final nodeOut = nodeOfPoint[pinOut];
        if (current == null || !current.isFinite) {
          if (nodeOut != null) failedNodes.add(nodeOut);
          continue;
        }
        injections[pointToId[pinOut]!] += current;
        continue;
      }
      final pinA = part.pins[0];
      final pinB = part.pins[1];
      final nodeA = nodeOfPoint[pinA];
      final nodeB = nodeOfPoint[pinB];
      if (current == null || !current.isFinite) {
        if (nodeA != null) failedNodes.add(nodeA);
        if (nodeB != null) failedNodes.add(nodeB);
        continue;
      }
      injections[pointToId[pinA]!] -= current;
      injections[pointToId[pinB]!] += current;
    }

    // 5. Find connected components and run Tarjan bridge-finding (by edge id
    //    so parallel edges in a multigraph are never treated as bridges).
    final compOf = List<int>.filled(vertexCount, -1);
    final disc = List<int>.filled(vertexCount, -1);
    final low = List<int>.filled(vertexCount, 0);
    final subSum = List<double>.filled(vertexCount, 0.0);
    final subAbs = List<double>.filled(vertexCount, 0.0);
    final subHasHub = List<bool>.filled(vertexCount, false);
    final compSum = <int, double>{};
    final compAbs = <int, double>{};
    final compHasHub = <int, bool>{};
    final bridgeParentEdge = <_GraphEdge>[];
    final isBridge = List<bool>.filled(edges.length, false);
    var timer = 0;
    var nextComp = 0;

    void dfs(int u, int? parentEdgeId, int compId) {
      compOf[u] = compId;
      disc[u] = low[u] = timer++;
      var sum = injections[u];
      var absSum = injections[u].abs();
      var hasHub = u == groundHubId;

      for (final edge in adj[u]) {
        if (edge.id == parentEdgeId) continue;
        final v = edge.u == u ? edge.v : edge.u;
        if (disc[v] == -1) {
          dfs(v, edge.id, compId);
          sum += subSum[v];
          absSum += subAbs[v];
          if (subHasHub[v]) hasHub = true;
          low[u] = math.min(low[u], low[v]);
          if (low[v] > disc[u]) {
            isBridge[edge.id] = true;
            bridgeParentEdge.add(edge);
          }
        } else {
          low[u] = math.min(low[u], disc[v]);
        }
      }

      subSum[u] = sum;
      subAbs[u] = absSum;
      subHasHub[u] = hasHub;
    }

    for (var v = 0; v < vertexCount; v++) {
      if (disc[v] != -1) continue;
      final compId = nextComp++;
      dfs(v, null, compId);
      compSum[compId] = subSum[v];
      compAbs[compId] = subAbs[v];
      compHasHub[compId] = subHasHub[v];
    }

    // 6. Fail-safe checks per node:
    //    - All points belonging to a node must lie in one connected component
    //      (ground counted through groundHub).
    //    - Every hub-free component must satisfy KCL (sum of injections ≈ 0).
    final nodeComp = <String, int>{};
    for (final entry in nodeOfPoint.entries) {
      final node = entry.value;
      final vId = pointToId[entry.key];
      if (vId == null) continue;
      final cId = compOf[vId];
      final existing = nodeComp[node];
      if (existing == null) {
        nodeComp[node] = cId;
      } else if (existing != cId) {
        failedNodes.add(node);
      }
      if (node == groundName && cId != compOf[groundHubId]) {
        failedNodes.add(node);
      }
    }

    final badComps = <int>{};
    for (var cId = 0; cId < nextComp; cId++) {
      if (compHasHub[cId] == true) continue;
      final sum = compSum[cId] ?? 0.0;
      final absRef = compAbs[cId] ?? 0.0;
      final tol = 1e-9 + 1e-6 * absRef;
      if (sum.abs() > tol) {
        badComps.add(cId);
      }
    }

    // 7. Compute exact bridge currents oriented so current >= 0 (from -> to),
    //    and identify any bridge that has exactly one non-GND part pin on
    //    either side (excluding GND pins).
    final result = <_AtomicEdgeKey, WireSegmentCurrent?>{};
    final seriesResult = <_AtomicEdgeKey, SeriesWireElement?>{};
    for (final key in seenAtomicEdges) {
      result[key] = null;
      seriesResult[key] = null;
    }

    final hasOpamp = schematic.parts.any((p) => p.type == PartType.opamp);

    ({List<SeriesWireElement> pins, bool hasHub}) collectPinsOnSide(
      int startVertex,
      int blockedEdgeId,
    ) {
      final visited = <int>{startVertex};
      final stack = <int>[startVertex];
      final found = <SeriesWireElement>[];
      var hasHub = false;
      while (stack.isNotEmpty) {
        final curr = stack.removeLast();
        if (curr == groundHubId) {
          hasHub = true;
          if (hasOpamp) return (pins: found, hasHub: true);
        }
        found.addAll(nonGndPinsAtVertex[curr]);
        if (found.length > 1) return (pins: found, hasHub: hasHub);
        for (final e in adj[curr]) {
          if (e.id == blockedEdgeId) continue;
          final next = e.u == curr ? e.v : e.u;
          if (visited.add(next)) {
            stack.add(next);
          }
        }
      }
      return (pins: found, hasHub: hasHub);
    }

    for (final edge in bridgeParentEdge) {
      final key = edge.key;
      if (key == null || !isBridge[edge.id]) continue;

      final pU = idToPoint[edge.u];
      final nodeName = nodeOfPoint[pU] ?? nodeOfPoint[idToPoint[edge.v]];
      final compId = compOf[edge.u];
      if (badComps.contains(compId)) continue;
      if (nodeName != null && failedNodes.contains(nodeName)) continue;

      // Series element check (independent of current sign).
      // Op-amp input pins (inp, inn) are never returned as a series element.
      bool isOpampInput(SeriesWireElement e) =>
          e.partType == PartType.opamp && e.pinIndex != 2;

      final sideU = collectPinsOnSide(edge.u, edge.id);
      final sideUEligible =
          (!hasOpamp || !sideU.hasHub) &&
          sideU.pins.length == 1 &&
          !isOpampInput(sideU.pins.first);
      if (sideUEligible) {
        seriesResult[key] = sideU.pins.first;
      } else {
        final sideV = collectPinsOnSide(edge.v, edge.id);
        final sideVEligible =
            (!hasOpamp || !sideV.hasHub) &&
            sideV.pins.length == 1 &&
            !isOpampInput(sideV.pins.first);
        if (sideVEligible) {
          seriesResult[key] = sideV.pins.first;
        }
      }

      // Identify DFS parent (smaller disc) and child (larger disc).
      final int parentId;
      final int childId;
      if (disc[edge.u] < disc[edge.v]) {
        parentId = edge.u;
        childId = edge.v;
      } else {
        parentId = edge.v;
        childId = edge.u;
      }

      // Compute current flowing from childId to parentId.
      // If child subtree does NOT contain groundHub, current exiting child
      // toward parent equals sum of injections in child subtree.
      // Otherwise parent side does NOT contain groundHub, so current entering
      // child from parent equals (compSum - childSum).
      final GridPoint from;
      final GridPoint to;
      final double signedCurrent;
      if (!subHasHub[childId]) {
        signedCurrent = subSum[childId];
        from = idToPoint[childId];
        to = idToPoint[parentId];
      } else {
        signedCurrent = (compSum[compId] ?? 0.0) - subSum[childId];
        from = idToPoint[parentId];
        to = idToPoint[childId];
      }

      final cleaned = signedCurrent.abs() < 1e-15 ? 0.0 : signedCurrent;
      if (cleaned >= 0.0) {
        result[key] = WireSegmentCurrent(from: from, to: to, current: cleaned);
      } else {
        result[key] = WireSegmentCurrent(from: to, to: from, current: -cleaned);
      }
    }

    return WireCurrents._(
      edgeCurrents: result,
      seriesElements: seriesResult,
      allPoints: idToPoint,
    );
  }

  /// Looks up the single non-GND part pin in series with atomic segment
  /// [a]-[b], if that segment is a bridge isolating exactly one non-GND pin.
  SeriesWireElement? seriesElementForSegment(GridPoint a, GridPoint b) {
    if (a == b) return null;
    final key = _AtomicEdgeKey(a, b);
    return _seriesElements[key];
  }

  /// Finds the atomic sub-segment of drawn segment [segA]-[segB] closest to
  /// (and containing) ([gx], [gy]) and returns its unique series non-GND
  /// element, or `null` if ambiguous/non-series.
  SeriesWireElement? seriesElementAtPointOnSegment(
    GridPoint segA,
    GridPoint segB,
    double gx,
    double gy,
  ) {
    final pair = _atomicPairAtPoint(segA, segB, gx, gy);
    if (pair == null) return null;
    return seriesElementForSegment(pair.$1, pair.$2);
  }

  (GridPoint, GridPoint)? _atomicPairAtPoint(
    GridPoint segA,
    GridPoint segB,
    double gx,
    double gy,
  ) {
    if (segA == segB || (segA.x != segB.x && segA.y != segB.y)) return null;
    final collinear = <GridPoint>[
      for (final pt in _allPoints)
        if (_pointOnSegment(pt, segA, segB)) pt,
    ]..sort(_comparePoints);
    if (collinear.length < 2) return null;

    final isHorizontal = segA.y == segB.y;
    final t = isHorizontal ? gx : gy;
    var bestIdx = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < collinear.length - 1; i++) {
      final p0 = collinear[i];
      final p1 = collinear[i + 1];
      final t0 = (isHorizontal ? p0.x : p0.y).toDouble();
      final t1 = (isHorizontal ? p1.x : p1.y).toDouble();
      if (t >= t0 - 1e-6 && t <= t1 + 1e-6) {
        return (p0, p1);
      }
      final dist = math.min((t - t0).abs(), (t - t1).abs());
      if (dist < bestDist) {
        bestDist = dist;
        bestIdx = i;
      }
    }
    return (collinear[bestIdx], collinear[bestIdx + 1]);
  }

  /// Looks up the exact current of an atomic segment between [a] and [b].
  /// Returns `null` if the segment lies on a cycle, is ambiguous, or failed KCL.
  WireSegmentCurrent? currentForSegment(GridPoint a, GridPoint b) {
    if (a == b) return null;
    final key = _AtomicEdgeKey(a, b);
    if (_edgeCurrents.containsKey(key)) {
      return _edgeCurrents[key];
    }
    return null;
  }

  /// Finds the atomic sub-segment of drawn segment [segA]-[segB] closest to
  /// (and containing) [point], and returns its [WireSegmentCurrent] or `null`.
  WireSegmentCurrent? currentAtPointOnSegment(
    GridPoint segA,
    GridPoint segB,
    double gx,
    double gy,
  ) {
    final pair = _atomicPairAtPoint(segA, segB, gx, gy);
    if (pair == null) return null;
    return currentForSegment(pair.$1, pair.$2);
  }
}
