import '../model/schematic.dart';

class _UnionFind {
  _UnionFind(int size)
      : _parent = List<int>.generate(size, (i) => i),
        _rank = List<int>.filled(size, 0);

  final List<int> _parent;
  final List<int> _rank;

  int find(int x) {
    var root = x;
    while (_parent[root] != root) {
      root = _parent[root];
    }
    var current = x;
    while (_parent[current] != root) {
      final next = _parent[current];
      _parent[current] = root;
      current = next;
    }
    return root;
  }

  void union(int a, int b) {
    var rootA = find(a);
    var rootB = find(b);
    if (rootA == rootB) {
      return;
    }
    if (_rank[rootA] < _rank[rootB]) {
      final tmp = rootA;
      rootA = rootB;
      rootB = tmp;
    }
    _parent[rootB] = rootA;
    if (_rank[rootA] == _rank[rootB]) {
      _rank[rootA]++;
    }
  }
}

class WireSegment {
  const WireSegment(this.a, this.b);

  final GridPoint a;
  final GridPoint b;
}

bool pointOnOrthogonalSegment(GridPoint pt, GridPoint a, GridPoint b) {
  if (a.y == b.y) {
    final minX = a.x < b.x ? a.x : b.x;
    final maxX = a.x > b.x ? a.x : b.x;
    return pt.y == a.y && pt.x >= minX && pt.x <= maxX;
  }
  final minY = a.y < b.y ? a.y : b.y;
  final maxY = a.y > b.y ? a.y : b.y;
  return pt.x == a.x && pt.y >= minY && pt.y <= maxY;
}

/// Union-Find connectivity graph built from part pins and orthogonal wires.
class SchematicConnectivity {
  SchematicConnectivity._({
    required this.points,
    required this.pointIndex,
    required this.segments,
    required _UnionFind uf,
  }) : _uf = uf;

  factory SchematicConnectivity.fromPinsAndWires({
    required List<List<GridPoint>> partPins,
    required List<List<GridPoint>> wires,
  }) {
    final pointIndex = <GridPoint, int>{};
    final points = <GridPoint>[];

    void registerPoint(GridPoint pt) {
      if (!pointIndex.containsKey(pt)) {
        pointIndex[pt] = points.length;
        points.add(pt);
      }
    }

    for (final pins in partPins) {
      for (final pin in pins) {
        registerPoint(pin);
      }
    }
    for (final wire in wires) {
      for (final vertex in wire) {
        registerPoint(vertex);
      }
    }

    final uf = _UnionFind(points.length);
    final segments = <WireSegment>[];

    for (final wire in wires) {
      for (var i = 0; i < wire.length - 1; i++) {
        final a = wire[i];
        final b = wire[i + 1];
        if (a.x != b.x && a.y != b.y) {
          throw FormatException(
            'Wire segment from $a to $b must be horizontal or vertical '
            '(field "wires").',
          );
        }
        segments.add(WireSegment(a, b));
        final idxA = pointIndex[a]!;
        uf.union(idxA, pointIndex[b]!);
        for (var pIdx = 0; pIdx < points.length; pIdx++) {
          if (pointOnOrthogonalSegment(points[pIdx], a, b)) {
            uf.union(idxA, pIdx);
          }
        }
      }
    }

    return SchematicConnectivity._(
      points: points,
      pointIndex: pointIndex,
      segments: segments,
      uf: uf,
    );
  }

  final List<GridPoint> points;
  final Map<GridPoint, int> pointIndex;
  final List<WireSegment> segments;
  final _UnionFind _uf;

  int rootOfPoint(GridPoint pt) => _uf.find(pointIndex[pt]!);

  /// Finds the unique net root that [pt] lies on (either directly registered
  /// or strictly on a single connected net's wire segment(s)). Returns null if
  /// [pt] lies on no segment. Throws [FormatException] naming [field] if [pt]
  /// lies at a crossing of multiple unconnected wires.
  int? findRootForControlPoint(
    GridPoint pt, {
    required String partId,
    required String field,
  }) {
    if (pointIndex.containsKey(pt)) {
      return rootOfPoint(pt);
    }
    final matchedRoots = <int>{};
    for (final segment in segments) {
      if (pointOnOrthogonalSegment(pt, segment.a, segment.b)) {
        matchedRoots.add(rootOfPoint(segment.a));
      }
    }
    if (matchedRoots.length > 1) {
      throw FormatException(
        'Control point $pt lies on multiple unconnected wires '
        '(field "$field") in part "$partId".',
      );
    }
    if (matchedRoots.isEmpty) {
      return null;
    }
    return matchedRoots.single;
  }
}
