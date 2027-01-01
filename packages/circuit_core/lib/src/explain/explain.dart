import 'dart:collection';

import '../model/netlist.dart';
import '../model/query.dart';
import '../solver/mna.dart';
import '../solver/validation.dart';
import 'models.dart';

bool _isVoltageType(ElementType type) =>
    type == ElementType.v ||
    type == ElementType.vcvs ||
    type == ElementType.ccvs;

bool _isDcVoltageType(ElementType type) =>
    _isVoltageType(type) || type == ElementType.l;

bool _isDependent(ElementType type) =>
    type == ElementType.vcvs ||
    type == ElementType.vccs ||
    type == ElementType.ccvs ||
    type == ElementType.cccs;

int _compareNodes(String a, String b) {
  final numA = double.tryParse(a);
  final numB = double.tryParse(b);
  final validA = numA != null && numA.isFinite;
  final validB = numB != null && numB.isFinite;
  if (validA && validB) {
    final cmp = numA.compareTo(numB);
    if (cmp != 0) {
      return cmp;
    }
    return a.compareTo(b);
  }
  if (validA) {
    return -1;
  }
  if (validB) {
    return 1;
  }
  return a.compareTo(b);
}

class _UnionFind {
  _UnionFind(int size) : _parent = List<int>.generate(size, (i) => i);

  final List<int> _parent;

  int find(int x) {
    var root = x;
    while (_parent[root] != root) {
      root = _parent[root];
    }
    var cur = x;
    while (_parent[cur] != root) {
      final next = _parent[cur];
      _parent[cur] = root;
      cur = next;
    }
    return root;
  }

  void union(int a, int b) {
    final rootA = find(a);
    final rootB = find(b);
    if (rootA != rootB) {
      _parent[rootB] = rootA;
    }
  }
}

double _cleanZero(double value) => value == 0.0 ? 0.0 : value;

Set<String> _findVoltageSourcesWithUnknownCurrent(
  List<Element> elements,
  Map<String, Element> byId,
) {
  final result = <String>{};
  final visited = <String>{};
  final queue = Queue<String>();

  for (final element in elements) {
    final control = element.control;
    if (control != null && control.isCurrent) {
      final ref = control.current!;
      if (visited.add(ref)) {
        queue.add(ref);
      }
    }
  }

  while (queue.isNotEmpty) {
    final id = queue.removeFirst();
    final element = byId[id]!;
    if (_isDcVoltageType(element.type)) {
      result.add(id);
    } else if (element.type == ElementType.cccs) {
      final ref = element.control!.current!;
      if (visited.add(ref)) {
        queue.add(ref);
      }
    }
  }

  return result;
}

Set<String> _findCccsCycleBreakers(
  List<Element> elements,
  Map<String, Element> byId,
) {
  final breakers = <String>{};
  // 0 = unvisited, 1 = on stack, 2 = done
  final state = <String, int>{};

  for (final element in elements) {
    if (element.type != ElementType.cccs) {
      continue;
    }
    if ((state[element.id] ?? 0) != 0) {
      continue;
    }
    final path = <String>[];
    String? cur = element.id;
    while (cur != null) {
      final curElement = byId[cur]!;
      if (curElement.type != ElementType.cccs) {
        break;
      }
      final st = state[cur] ?? 0;
      if (st == 1) {
        breakers.add(cur);
        break;
      }
      if (st == 2) {
        break;
      }
      state[cur] = 1;
      path.add(cur);
      cur = curElement.control!.current!;
    }
    for (final id in path) {
      state[id] = 2;
    }
  }

  return breakers;
}

List<String> _findControlledOpampIds(
  List<Element> elements,
  Map<String, Element> byId,
) {
  final matched = <String>{};
  final visited = <String>{};
  final queue = Queue<String>();

  for (final element in elements) {
    final control = element.control;
    if (control != null && control.isCurrent) {
      final ref = control.current!;
      if (visited.add(ref)) {
        queue.add(ref);
      }
    }
  }

  while (queue.isNotEmpty) {
    final id = queue.removeFirst();
    final element = byId[id]!;
    if (element.type == ElementType.opamp) {
      matched.add(id);
    } else if (element.type == ElementType.cccs) {
      final ref = element.control!.current!;
      if (visited.add(ref)) {
        queue.add(ref);
      }
    }
  }

  if (matched.isEmpty) {
    return const [];
  }
  return [
    for (final element in elements)
      if (matched.contains(element.id)) element.id,
  ];
}

Explanation explain(Netlist netlist) {
  final solution = solve(netlist);
  final ground = netlist.ground;
  final elements = netlist.elements;
  final byId = <String, Element>{for (final e in elements) e.id: e};

  final controlledOpampIds = _findControlledOpampIds(elements, byId);
  if (controlledOpampIds.isNotEmpty) {
    throw ExplainNotSupported(controlledOpampIds);
  }

  final allNodesSet = <String>{ground};
  for (final element in elements) {
    allNodesSet.addAll(element.nodes);
  }
  final allNodes = allNodesSet.toList()..sort(_compareNodes);
  final nodeIndex = <String, int>{
    for (var i = 0; i < allNodes.length; i++) allNodes[i]: i,
  };

  final unknownVoltageSources =
      _findVoltageSourcesWithUnknownCurrent(elements, byId);
  final cycleBreakers = _findCccsCycleBreakers(elements, byId);

  List<Term> voltageDiffTerms(String p, String n, double scale) {
    final s = _cleanZero(scale);
    if (s == 0.0 || p == n) {
      return const [Constant(0.0)];
    }
    final terms = <Term>[];
    if (p != ground) {
      terms.add(NodeVoltage(s, p));
    }
    if (n != ground) {
      terms.add(NodeVoltage(_cleanZero(-s), n));
    }
    return terms.isEmpty ? const [Constant(0.0)] : terms;
  }

  List<Term> currentExpr(String elementId, double scale) {
    final s = _cleanZero(scale);
    if (s == 0.0) {
      return const [Constant(0.0)];
    }
    if (unknownVoltageSources.contains(elementId) ||
        cycleBreakers.contains(elementId)) {
      return [UnknownCurrent(s, elementId)];
    }
    final element = byId[elementId]!;
    switch (element.type) {
      case ElementType.r:
        return [
          ResistorCurrent(
            coef: s,
            from: element.nodes[0],
            to: element.nodes[1],
            elementId: element.id,
          ),
        ];
      case ElementType.i:
        return [Constant(_cleanZero(s * element.value))];
      case ElementType.vccs:
        final ctrl = element.control!.voltage!;
        return voltageDiffTerms(ctrl[0], ctrl[1], s * element.value);
      case ElementType.cccs:
        return currentExpr(element.control!.current!, s * element.value);
      case ElementType.v:
      case ElementType.vcvs:
      case ElementType.ccvs:
      case ElementType.l:
        return [UnknownCurrent(s, elementId)];
      case ElementType.c:
        return const [Constant(0.0)];
      case ElementType.opamp:
        throw StateError('OPAMP is not supported by explain.');
    }
  }

  Equation constraintEquation(Element element) {
    final left = voltageDiffTerms(element.nodes[0], element.nodes[1], 1.0);
    final List<Term> right;
    switch (element.type) {
      case ElementType.v:
        right = [Constant(_cleanZero(element.value))];
      case ElementType.vcvs:
        final ctrl = element.control!.voltage!;
        right = voltageDiffTerms(ctrl[0], ctrl[1], element.value);
      case ElementType.ccvs:
        right = currentExpr(element.control!.current!, element.value);
      case ElementType.r:
      case ElementType.i:
      case ElementType.vccs:
      case ElementType.cccs:
      case ElementType.opamp:
      case ElementType.c:
      case ElementType.l:
        throw StateError(element.type.jsonName);
    }
    return Equation(left: left, right: right);
  }

  // Group nodes joined by DC voltage-type elements (including L) not in S.
  final uf = _UnionFind(allNodes.length);
  for (final element in elements) {
    if (_isDcVoltageType(element.type) &&
        !unknownVoltageSources.contains(element.id)) {
      uf.union(nodeIndex[element.nodes[0]]!, nodeIndex[element.nodes[1]]!);
    }
  }
  // Join each op-amp output node with ground so no KCL/supernode is written
  // for it or for nodes tied to it via non-S voltage sources.
  for (final element in elements) {
    if (element.type == ElementType.opamp) {
      uf.union(nodeIndex[element.nodes[2]]!, nodeIndex[ground]!);
    }
  }
  final groundRoot = uf.find(nodeIndex[ground]!);
  final groupMap = <int, List<String>>{};
  for (final node in allNodes) {
    final root = uf.find(nodeIndex[node]!);
    if (root == groundRoot) {
      continue;
    }
    groupMap.putIfAbsent(root, () => <String>[]).add(node);
  }
  final nonGroundGroups = groupMap.values.toList()
    ..sort((a, b) => _compareNodes(a.first, b.first));

  final steps = <ExplainStep>[];

  // 1. reference
  steps.add(
    ExplainStep(
      kind: StepKind.reference,
      nodes: [ground],
      equations: [
        Equation(
          left: [NodeVoltage(1.0, ground)],
          right: const [Constant(0.0)],
        ),
      ],
    ),
  );

  // 1b. dcSteadyState (only when C or L is present in DC)
  final reactiveElements = <Element>[
    for (final e in elements)
      if (e.type == ElementType.c || e.type == ElementType.l) e,
  ];
  final inductorEquations = <Equation>[];
  if (reactiveElements.isNotEmpty) {
    final steadyNodes = <String>{};
    final steadyEquations = <Equation>[];
    for (final element in reactiveElements) {
      steadyNodes.addAll(element.nodes);
      if (element.type == ElementType.c) {
        steadyEquations.add(
          Equation(
            left: [UnknownCurrent(1.0, element.id)],
            right: const [Constant(0.0)],
          ),
        );
      } else {
        final eq = Equation(
          left: voltageDiffTerms(element.nodes[0], element.nodes[1], 1.0),
          right: const [Constant(0.0)],
        );
        steadyEquations.add(eq);
        inductorEquations.add(eq);
      }
    }
    final orderedSteadyNodes = steadyNodes.toList()..sort(_compareNodes);
    steps.add(
      ExplainStep(
        kind: StepKind.dcSteadyState,
        nodes: orderedSteadyNodes,
        elements: [for (final e in reactiveElements) e.id],
        equations: steadyEquations,
      ),
    );
  }

  // 2. knownVoltages (nodes tied to ground via independent V or L not in S)
  final vAdj = <String, List<(String, double, String)>>{};
  for (final element in elements) {
    if ((element.type == ElementType.v || element.type == ElementType.l) &&
        !unknownVoltageSources.contains(element.id)) {
      final a = element.nodes[0];
      final b = element.nodes[1];
      final delta = element.type == ElementType.l ? 0.0 : element.value;
      vAdj.putIfAbsent(b, () => []).add((a, delta, element.id));
      vAdj.putIfAbsent(a, () => []).add((b, -delta, element.id));
    }
  }
  final knownValues = <String, double>{ground: 0.0};
  final knownElements = <String>{};
  final queue = Queue<String>()..add(ground);
  while (queue.isNotEmpty) {
    final cur = queue.removeFirst();
    final curV = knownValues[cur]!;
    final edges = vAdj[cur];
    if (edges == null) {
      continue;
    }
    for (final (next, delta, elemId) in edges) {
      if (!knownValues.containsKey(next)) {
        knownValues[next] = _cleanZero(curV + delta);
        knownElements.add(elemId);
        queue.add(next);
      }
    }
  }
  final knownNodes = knownValues.keys.where((n) => n != ground).toList()
    ..sort(_compareNodes);
  if (knownNodes.isNotEmpty) {
    final orderedKnownElements = <String>[
      for (final e in elements)
        if (knownElements.contains(e.id)) e.id,
    ];
    steps.add(
      ExplainStep(
        kind: StepKind.knownVoltages,
        nodes: knownNodes,
        elements: orderedKnownElements,
        equations: [
          for (final node in knownNodes)
            Equation(
              left: [NodeVoltage(1.0, node)],
              right: [Constant(knownValues[node]!)],
            ),
        ],
      ),
    );
  }

  // 3. controlVariables
  final dependentElements = <Element>[
    for (final e in elements)
      if (_isDependent(e.type)) e,
  ];
  if (dependentElements.isNotEmpty) {
    final ctrlEquations = <Equation>[];
    for (final element in dependentElements) {
      final control = element.control!;
      final right = control.isVoltage
          ? voltageDiffTerms(control.voltage![0], control.voltage![1], 1.0)
          : currentExpr(control.current!, 1.0);
      ctrlEquations.add(
        Equation(
          left: [ControlVariable(element.id)],
          right: right,
        ),
      );
    }
    steps.add(
      ExplainStep(
        kind: StepKind.controlVariables,
        elements: [for (final e in dependentElements) e.id],
        equations: ctrlEquations,
      ),
    );
  }

  // 4. opampIdeal (one per op-amp, in element order)
  final opampIdealEquations = <Equation>[];
  for (final element in elements) {
    if (element.type != ElementType.opamp) {
      continue;
    }
    final inp = element.nodes[0];
    final inn = element.nodes[1];
    final eq = Equation(
      left: voltageDiffTerms(inp, ground, 1.0),
      right: voltageDiffTerms(inn, ground, 1.0),
    );
    opampIdealEquations.add(eq);
    steps.add(
      ExplainStep(
        kind: StepKind.opampIdeal,
        nodes: List<String>.from(element.nodes),
        elements: [element.id],
        equations: [eq],
      ),
    );
  }

  // 5. supernode (groups of 2+ nodes without ground)
  for (final group in nonGroundGroups) {
    if (group.length < 2) {
      continue;
    }
    final groupSet = group.toSet();
    final internalElements = <Element>[
      for (final e in elements)
        if (_isDcVoltageType(e.type) &&
            !unknownVoltageSources.contains(e.id) &&
            groupSet.contains(e.nodes[0]) &&
            groupSet.contains(e.nodes[1]))
          e,
    ];
    steps.add(
      ExplainStep(
        kind: StepKind.supernode,
        nodes: group,
        elements: [for (final e in internalElements) e.id],
      ),
    );
  }

  // 5. kcl (one per group without ground)
  final kclEquations = <Equation>[];
  for (final group in nonGroundGroups) {
    final groupSet = group.toSet();
    final terms = <Term>[];
    final boundaryElements = <String>[];
    for (final element in elements) {
      if (element.type == ElementType.opamp || element.type == ElementType.c) {
        continue;
      }
      final aIn = groupSet.contains(element.nodes[0]);
      final bIn = groupSet.contains(element.nodes[1]);
      if (aIn == bIn) {
        continue;
      }
      boundaryElements.add(element.id);
      final sign = aIn ? 1.0 : -1.0;
      terms.addAll(currentExpr(element.id, sign));
    }
    final eq = Equation(
      left: terms.isEmpty ? const [Constant(0.0)] : terms,
      right: const [Constant(0.0)],
    );
    kclEquations.add(eq);
    steps.add(
      ExplainStep(
        kind: StepKind.kcl,
        nodes: group,
        elements: boundaryElements,
        equations: [eq],
      ),
    );
  }

  // 6. constraint (one per voltage-type element, S included)
  final constraintEquations = <Equation>[];
  for (final element in elements) {
    if (!_isVoltageType(element.type)) {
      continue;
    }
    final eq = constraintEquation(element);
    constraintEquations.add(eq);
    steps.add(
      ExplainStep(
        kind: StepKind.constraint,
        nodes: List<String>.from(element.nodes),
        elements: [element.id],
        equations: [eq],
      ),
    );
  }

  // 7. solution (KCL + constraints + CCCS cycle definitions)
  final cycleEquations = <Equation>[
    for (final element in elements)
      if (cycleBreakers.contains(element.id))
        Equation(
          left: [UnknownCurrent(1.0, element.id)],
          right: currentExpr(element.control!.current!, element.value),
        ),
  ];
  final systemEquations = <Equation>[
    ...opampIdealEquations,
    ...inductorEquations,
    ...kclEquations,
    ...constraintEquations,
    ...cycleEquations,
  ];
  final nonGroundNodes = allNodes.where((n) => n != ground).toList();
  final unknownCurrentElements = <String>[
    for (final element in elements)
      if (unknownVoltageSources.contains(element.id) ||
          cycleBreakers.contains(element.id))
        element.id,
  ];
  if (systemEquations.isNotEmpty) {
    steps.add(
      ExplainStep(
        kind: StepKind.solution,
        nodes: nonGroundNodes,
        elements: unknownCurrentElements,
        equations: systemEquations,
      ),
    );
  }

  // opampOutput (one per op-amp, after solution)
  for (final element in elements) {
    if (element.type != ElementType.opamp) {
      continue;
    }
    final out = element.nodes[2];
    final rightTerms = <Term>[];
    for (final other in elements) {
      if (other.type == ElementType.opamp) {
        continue;
      }
      final a = other.nodes[0];
      final b = other.nodes[1];
      if (a == b) {
        continue;
      }
      if (a == out) {
        rightTerms.addAll(currentExpr(other.id, 1.0));
      } else if (b == out) {
        rightTerms.addAll(currentExpr(other.id, -1.0));
      }
    }
    final eq = Equation(
      left: [UnknownCurrent(1.0, element.id)],
      right: rightTerms.isEmpty ? const [Constant(0.0)] : rightTerms,
    );
    steps.add(
      ExplainStep(
        kind: StepKind.opampOutput,
        nodes: [out],
        elements: [element.id],
        equations: [eq],
      ),
    );
  }

  // results
  if (elements.isNotEmpty) {
    final queriedNodes = <String>{};
    final queriedElements = <String>{};
    var hasValueQueries = false;
    for (final query in netlist.queries) {
      switch (query) {
        case NetlistVoltageQuery(:final between):
          hasValueQueries = true;
          queriedNodes.addAll(between);
        case NetlistCurrentQuery(:final element):
          hasValueQueries = true;
          queriedElements.add(element);
        case NetlistPowerQuery(:final element):
          hasValueQueries = true;
          queriedElements.add(element);
        case NetlistTheveninQuery():
        case NetlistNortonQuery():
          break;
      }
    }

    if (hasValueQueries) {
      steps.add(
        ExplainStep(
          kind: StepKind.results,
          nodes: allNodes.where(queriedNodes.contains).toList(),
          elements: [
            for (final e in elements)
              if (queriedElements.contains(e.id)) e.id,
          ],
        ),
      );
    } else {
      steps.add(
        ExplainStep(
          kind: StepKind.results,
          nodes: allNodes,
          elements: [for (final e in elements) e.id],
        ),
      );
    }
  }

  return Explanation(steps: steps, solution: solution);
}
