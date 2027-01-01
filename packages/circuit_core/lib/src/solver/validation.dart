import 'dart:collection';

import '../model/netlist.dart';

sealed class CircuitError implements Exception {
  CircuitError(this.message, List<String> involvedIds)
      : involvedIds = List<String>.unmodifiable(involvedIds);

  final String message;
  final List<String> involvedIds;

  @override
  String toString() =>
      '$runtimeType: $message (involved: ${involvedIds.join(', ')})';
}

final class NoGround extends CircuitError {
  NoGround(String ground)
      : super('No element touches ground node "$ground".', [ground]);
}

final class FloatingNode extends CircuitError {
  FloatingNode(List<String> nodeIds)
      : super('Node(s) not connected to ground.', nodeIds);
}

final class VoltageSourceLoop extends CircuitError {
  VoltageSourceLoop(List<String> elementIds)
      : super('Loop made solely of voltage sources.', elementIds);
}

final class CurrentSourceCutset extends CircuitError {
  CurrentSourceCutset(List<String> ids)
      : super(
          'Node(s) cut off from ground after removing current sources.',
          ids,
        );
}

final class SingularCircuit extends CircuitError {
  SingularCircuit(List<String> involvedIds)
      : super(
          'Circuit matrix is singular (relative pivot below 1e-12).',
          involvedIds,
        );
}

final class MissingValue extends CircuitError {
  MissingValue(List<String> partIds)
      : super(
          'Missing value for part(s): ${partIds.join(', ')}.',
          partIds,
        );
}

final class MissingControl extends CircuitError {
  MissingControl(List<String> partIds)
      : super(
          'Missing control for dependent source(s): ${partIds.join(', ')}.',
          partIds,
        );
}

final class NoEquivalent extends CircuitError {
  NoEquivalent(List<String> portNodes)
      : super(
          'Neither a Thevenin nor a Norton equivalent exists for port '
          '(${portNodes.join(', ')}).',
          portNodes,
        );
}

final class ExplainNotSupported extends CircuitError {
  ExplainNotSupported(List<String> opampIds)
      : super(
          'Step-by-step explanation is not yet supported for op-amp(s): '
          '${opampIds.join(', ')}.',
          opampIds,
        );
}

bool _isVoltageSource(ElementType type) =>
    type == ElementType.v ||
    type == ElementType.vcvs ||
    type == ElementType.ccvs ||
    type == ElementType.opamp;

bool _isCurrentSource(ElementType type) =>
    type == ElementType.i ||
    type == ElementType.vccs ||
    type == ElementType.cccs;

class _Edge {
  const _Edge(this.elementId, this.otherNode);

  final String elementId;
  final String otherNode;
}

/// Validates [netlist] structural constraints in the required order:
/// 1. [NoGround]
/// 2. [FloatingNode]
/// 3. [VoltageSourceLoop]
/// 4. [CurrentSourceCutset]
void validateNetlist(Netlist netlist) {
  final ground = netlist.ground;
  final elements = netlist.elements;

  final allNodes = <String>{};
  final fullAdj = <String, List<_Edge>>{};
  var touchesGround = false;

  for (final element in elements) {
    allNodes.addAll(element.nodes);
    if (element.nodes.contains(ground)) {
      touchesGround = true;
    }
    final (a, b) = element.type == ElementType.opamp
        ? (element.nodes[2], ground)
        : (element.nodes[0], element.nodes[1]);
    fullAdj.putIfAbsent(a, () => <_Edge>[]).add(_Edge(element.id, b));
    fullAdj.putIfAbsent(b, () => <_Edge>[]).add(_Edge(element.id, a));
  }

  // 1. NoGround
  if (!touchesGround) {
    throw NoGround(ground);
  }

  // 2. FloatingNode
  final reachable = _bfs(ground, fullAdj);
  final floatingNodes = allNodes.where((n) => !reachable.contains(n)).toList()
    ..sort();
  if (floatingNodes.isNotEmpty) {
    throw FloatingNode(floatingNodes);
  }

  // 3. VoltageSourceLoop (V, VCVS, CCVS, OPAMP)
  final loopIds = _findVoltageSourceLoop(elements, ground);
  if (loopIds != null) {
    throw VoltageSourceLoop(loopIds);
  }

  // 4. CurrentSourceCutset (remove I, VCCS, CCCS)
  final nonCurrentAdj = <String, List<_Edge>>{};
  for (final element in elements) {
    if (_isCurrentSource(element.type)) {
      continue;
    }
    final (a, b) = element.type == ElementType.opamp
        ? (element.nodes[2], ground)
        : (element.nodes[0], element.nodes[1]);
    nonCurrentAdj.putIfAbsent(a, () => <_Edge>[]).add(_Edge(element.id, b));
    nonCurrentAdj.putIfAbsent(b, () => <_Edge>[]).add(_Edge(element.id, a));
  }
  final reachableWithoutCurrent = _bfs(ground, nonCurrentAdj);
  final cutNodes = allNodes
      .where((n) => !reachableWithoutCurrent.contains(n))
      .toList()
    ..sort();
  if (cutNodes.isNotEmpty) {
    final crossingSources = <String>[];
    for (final element in elements) {
      if (!_isCurrentSource(element.type)) {
        continue;
      }
      final aReachable = reachableWithoutCurrent.contains(element.nodes[0]);
      final bReachable = reachableWithoutCurrent.contains(element.nodes[1]);
      if (aReachable != bReachable) {
        crossingSources.add(element.id);
      }
    }
    throw CurrentSourceCutset([...cutNodes, ...crossingSources]);
  }
}

Set<String> _bfs(String start, Map<String, List<_Edge>> adj) {
  final visited = <String>{start};
  final queue = Queue<String>()..add(start);
  while (queue.isNotEmpty) {
    final node = queue.removeFirst();
    final edges = adj[node];
    if (edges == null) {
      continue;
    }
    for (final edge in edges) {
      if (visited.add(edge.otherNode)) {
        queue.add(edge.otherNode);
      }
    }
  }
  return visited;
}

List<String>? _findVoltageSourceLoop(List<Element> elements, String ground) {
  final adj = <String, List<_Edge>>{};
  final nodes = <String>[];
  final seenNodes = <String>{};

  for (final element in elements) {
    if (!_isVoltageSource(element.type)) {
      continue;
    }
    final (a, b) = element.type == ElementType.opamp
        ? (element.nodes[2], ground)
        : (element.nodes[0], element.nodes[1]);
    if (a == b) {
      return [element.id];
    }
    if (seenNodes.add(a)) {
      nodes.add(a);
    }
    if (seenNodes.add(b)) {
      nodes.add(b);
    }
    adj.putIfAbsent(a, () => <_Edge>[]).add(_Edge(element.id, b));
    adj.putIfAbsent(b, () => <_Edge>[]).add(_Edge(element.id, a));
  }

  // 0 = unvisited, 1 = on stack, 2 = done
  final state = <String, int>{};
  final nodeStack = <String>[];
  final edgeStack = <String>[];

  List<String>? dfs(String node, String? parentEdgeId) {
    state[node] = 1;
    nodeStack.add(node);

    final edges = adj[node];
    if (edges != null) {
      for (final edge in edges) {
        if (edge.elementId == parentEdgeId) {
          continue;
        }
        final next = edge.otherNode;
        final nextState = state[next] ?? 0;
        if (nextState == 1) {
          final startIdx = nodeStack.indexOf(next);
          return [...edgeStack.sublist(startIdx), edge.elementId];
        }
        if (nextState == 0) {
          edgeStack.add(edge.elementId);
          final found = dfs(next, edge.elementId);
          if (found != null) {
            return found;
          }
          edgeStack.removeLast();
        }
      }
    }

    nodeStack.removeLast();
    state[node] = 2;
    return null;
  }

  for (final node in nodes) {
    if ((state[node] ?? 0) == 0) {
      final found = dfs(node, null);
      if (found != null) {
        return found;
      }
    }
  }

  return null;
}
