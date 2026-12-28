import '../model/netlist.dart';
import '../model/schematic.dart';

class ConversionResult {
  ConversionResult({
    required this.netlist,
    required Map<GridPoint, String> nodeOfPoint,
  }) : nodeOfPoint = Map<GridPoint, String>.unmodifiable(nodeOfPoint);

  final Netlist netlist;
  final Map<GridPoint, String> nodeOfPoint;
}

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

class _Segment {
  const _Segment(this.a, this.b);

  final GridPoint a;
  final GridPoint b;
}

bool _pointOnSegment(GridPoint pt, GridPoint a, GridPoint b) {
  if (a.y == b.y) {
    final minX = a.x < b.x ? a.x : b.x;
    final maxX = a.x > b.x ? a.x : b.x;
    return pt.y == a.y && pt.x >= minX && pt.x <= maxX;
  }
  final minY = a.y < b.y ? a.y : b.y;
  final maxY = a.y > b.y ? a.y : b.y;
  return pt.x == a.x && pt.y >= minY && pt.y <= maxY;
}

/// Converts a [schematic] into a [Netlist] using Union-Find connectivity over
/// part pins and orthogonal wire segments.
ConversionResult toNetlist(Schematic schematic) {
  const groundName = '0';

  final pointIndex = <GridPoint, int>{};
  final points = <GridPoint>[];

  void registerPoint(GridPoint pt) {
    if (!pointIndex.containsKey(pt)) {
      pointIndex[pt] = points.length;
      points.add(pt);
    }
  }

  for (final part in schematic.parts) {
    for (final pin in part.pins) {
      registerPoint(pin);
    }
  }
  for (final wire in schematic.wires) {
    for (final vertex in wire) {
      registerPoint(vertex);
    }
  }

  final uf = _UnionFind(points.length);
  final segments = <_Segment>[];

  for (final wire in schematic.wires) {
    for (var i = 0; i < wire.length - 1; i++) {
      final a = wire[i];
      final b = wire[i + 1];
      if (a.x != b.x && a.y != b.y) {
        throw FormatException(
          'Wire segment from $a to $b must be horizontal or vertical '
          '(field "wires").',
        );
      }
      segments.add(_Segment(a, b));
      final idxA = pointIndex[a]!;
      uf.union(idxA, pointIndex[b]!);
      for (var pIdx = 0; pIdx < points.length; pIdx++) {
        if (_pointOnSegment(points[pIdx], a, b)) {
          uf.union(idxA, pIdx);
        }
      }
    }
  }

  // Assign node names: any net containing a GND pin is "0".
  final nameOfRoot = <int, String>{};
  for (final part in schematic.parts) {
    if (part.type == PartType.gnd) {
      nameOfRoot[uf.find(pointIndex[part.pins[0]]!)] = groundName;
    }
  }

  // Remaining nets with at least one element pin get "1", "2", ... in order
  // of first appearance (parts in list order, pins in order).
  var nextNode = 1;
  for (final part in schematic.parts) {
    if (part.type == PartType.gnd) {
      continue;
    }
    for (final pin in part.pins) {
      final root = uf.find(pointIndex[pin]!);
      nameOfRoot.putIfAbsent(root, () => '${nextNode++}');
    }
  }

  // Map every pin and wire vertex on a named node to its node name.
  final nodeOfPoint = <GridPoint, String>{};
  for (final pt in points) {
    final name = nameOfRoot[uf.find(pointIndex[pt]!)];
    if (name != null) {
      nodeOfPoint[pt] = name;
    }
  }

  String resolveControlPoint(GridPoint pt, String partId) {
    final existing = nodeOfPoint[pt];
    if (existing != null) {
      return existing;
    }
    // Registered pins/vertices on unnamed nets must not resolve.
    if (pointIndex.containsKey(pt)) {
      throw FormatException(
        'Control point $pt is not on a named node '
        '(field "control.voltage") in part "$partId".',
      );
    }
    final matchedRoots = <int>{};
    for (final segment in segments) {
      if (_pointOnSegment(pt, segment.a, segment.b)) {
        matchedRoots.add(uf.find(pointIndex[segment.a]!));
      }
    }
    if (matchedRoots.length > 1) {
      throw FormatException(
        'Control point $pt lies on multiple unconnected wires '
        '(field "control.voltage") in part "$partId".',
      );
    }
    if (matchedRoots.isEmpty) {
      throw FormatException(
        'Control point $pt is not on a named node '
        '(field "control.voltage") in part "$partId".',
      );
    }
    final node = nameOfRoot[matchedRoots.single];
    if (node == null) {
      throw FormatException(
        'Control point $pt is not on a named node '
        '(field "control.voltage") in part "$partId".',
      );
    }
    nodeOfPoint[pt] = node;
    return node;
  }

  // Build Netlist elements (excluding GND parts).
  final elements = <Element>[];
  for (final part in schematic.parts) {
    if (part.type == PartType.gnd) {
      continue;
    }
    final nodes = part.pins.map((pin) => nodeOfPoint[pin]!).toList();
    Control? control;
    final rawControl = part.control;
    if (rawControl != null) {
      if (rawControl.isVoltage) {
        final ctrlPoints = rawControl.voltage!;
        control = Control.voltage([
          resolveControlPoint(ctrlPoints[0], part.id),
          resolveControlPoint(ctrlPoints[1], part.id),
        ]);
      } else {
        control = Control.current(rawControl.current!);
      }
    }
    elements.add(
      Element(
        id: part.id,
        type: part.type.toElementType(),
        nodes: nodes,
        value: part.value!,
        control: control,
      ),
    );
  }

  return ConversionResult(
    netlist: Netlist(
      version: schematic.version,
      ground: groundName,
      elements: elements,
    ),
    nodeOfPoint: nodeOfPoint,
  );
}
