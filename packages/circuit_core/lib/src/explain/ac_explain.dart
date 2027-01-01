import 'dart:collection';
import 'dart:math' as math;

import '../model/netlist.dart';
import '../model/query.dart';
import '../solver/ac_mna.dart';
import '../solver/complex.dart';
import '../solver/validation.dart';
import 'ac_models.dart';

bool _isAcVoltageType(ElementType type) =>
    type == ElementType.v ||
    type == ElementType.vcvs ||
    type == ElementType.ccvs;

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

Complex _cleanZ(Complex z) => Complex(
      z.re == 0.0 ? 0.0 : z.re,
      z.im == 0.0 ? 0.0 : z.im,
    );

Complex _sourcePhasor(Element element) {
  final ac = element.ac;
  if (ac == null) {
    return Complex.zero;
  }
  return _cleanZ(
    Complex.fromPolar(ac.amplitude, ac.phaseDeg * math.pi / 180.0),
  );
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
    if (_isAcVoltageType(element.type)) {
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

/// Generates a step-by-step phasor explanation for a single-frequency AC
/// [netlist]. Calls [solveAc] first so all solver/validation errors surface
/// before checking for unsupported current-controlled op-amp references.
AcExplanation explainAc(Netlist netlist) {
  final solution = solveAc(netlist);
  final ground = netlist.ground;
  final elements = netlist.elements;
  final frequency = netlist.acFrequency!;
  final omega = frequency.omega;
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

  List<AcTerm> voltageDiffTerms(String p, String n, Complex scale) {
    final s = _cleanZ(scale);
    if ((s.re == 0.0 && s.im == 0.0) || p == n) {
      return const [AcConstantTerm(Complex.zero)];
    }
    final terms = <AcTerm>[];
    if (p != ground) {
      terms.add(AcNodeVoltageTerm(s, p));
    }
    if (n != ground) {
      terms.add(AcNodeVoltageTerm(_cleanZ(-s), n));
    }
    return terms.isEmpty ? const [AcConstantTerm(Complex.zero)] : terms;
  }

  List<AcTerm> currentExpr(String elementId, Complex scale) {
    final s = _cleanZ(scale);
    if (s.re == 0.0 && s.im == 0.0) {
      return const [AcConstantTerm(Complex.zero)];
    }
    if (unknownVoltageSources.contains(elementId) ||
        cycleBreakers.contains(elementId)) {
      return [AcUnknownCurrentTerm(s, elementId)];
    }
    final element = byId[elementId]!;
    switch (element.type) {
      case ElementType.r:
        final g = Complex(1.0 / element.value);
        return voltageDiffTerms(element.nodes[0], element.nodes[1], s * g);
      case ElementType.c:
        final y = Complex(0.0, omega * element.value);
        return voltageDiffTerms(element.nodes[0], element.nodes[1], s * y);
      case ElementType.l:
        final y = Complex(0.0, -1.0 / (omega * element.value));
        return voltageDiffTerms(element.nodes[0], element.nodes[1], s * y);
      case ElementType.i:
        return [AcConstantTerm(_cleanZ(s * _sourcePhasor(element)))];
      case ElementType.vccs:
        final ctrl = element.control!.voltage!;
        return voltageDiffTerms(
          ctrl[0],
          ctrl[1],
          s * Complex(element.value),
        );
      case ElementType.cccs:
        return currentExpr(
          element.control!.current!,
          s * Complex(element.value),
        );
      case ElementType.v:
      case ElementType.vcvs:
      case ElementType.ccvs:
        return [AcUnknownCurrentTerm(s, elementId)];
      case ElementType.opamp:
        throw StateError('OPAMP is not handled via currentExpr.');
    }
  }

  AcEquation constraintEquation(Element element) {
    final left = voltageDiffTerms(element.nodes[0], element.nodes[1], Complex.one);
    final List<AcTerm> right;
    switch (element.type) {
      case ElementType.v:
        right = [AcConstantTerm(_sourcePhasor(element))];
      case ElementType.vcvs:
        final ctrl = element.control!.voltage!;
        right = voltageDiffTerms(ctrl[0], ctrl[1], Complex(element.value));
      case ElementType.ccvs:
        right = currentExpr(element.control!.current!, Complex(element.value));
      case ElementType.r:
      case ElementType.i:
      case ElementType.c:
      case ElementType.l:
      case ElementType.vccs:
      case ElementType.cccs:
      case ElementType.opamp:
        throw StateError(element.type.jsonName);
    }
    return AcEquation(left: left, right: right);
  }

  // Group nodes joined by AC voltage-type elements (v, vcvs, ccvs) not in S.
  final uf = _UnionFind(allNodes.length);
  for (final element in elements) {
    if (_isAcVoltageType(element.type) &&
        !unknownVoltageSources.contains(element.id)) {
      uf.union(nodeIndex[element.nodes[0]]!, nodeIndex[element.nodes[1]]!);
    }
  }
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

  final steps = <AcExplanationStep>[];

  // 1. phasorTransform (always emitted)
  final impedances = <ImpedanceEntry>[];
  final phasorSources = <PhasorSourceEntry>[];
  final transformIds = <String>[];
  for (final element in elements) {
    if (element.type == ElementType.c) {
      impedances.add(
        ImpedanceEntry(
          elementId: element.id,
          type: element.type,
          value: element.value,
          impedance: Complex(0.0, -1.0 / (omega * element.value)),
        ),
      );
      transformIds.add(element.id);
    } else if (element.type == ElementType.l) {
      impedances.add(
        ImpedanceEntry(
          elementId: element.id,
          type: element.type,
          value: element.value,
          impedance: Complex(0.0, omega * element.value),
        ),
      );
      transformIds.add(element.id);
    } else if (element.ac != null) {
      final ac = element.ac!;
      phasorSources.add(
        PhasorSourceEntry(
          elementId: element.id,
          type: element.type,
          amplitude: ac.amplitude,
          phaseDeg: ac.phaseDeg,
          phasor: _sourcePhasor(element),
        ),
      );
      transformIds.add(element.id);
    }
  }
  steps.add(
    AcExplanationStep(
      kind: AcStepKind.phasorTransform,
      elements: transformIds,
      impedances: impedances,
      phasorSources: phasorSources,
    ),
  );

  // 2. reference
  steps.add(
    AcExplanationStep(
      kind: AcStepKind.reference,
      nodes: [ground],
      equations: [
        AcEquation(
          left: [AcNodeVoltageTerm(Complex.one, ground)],
          right: const [AcConstantTerm(Complex.zero)],
        ),
      ],
    ),
  );

  // 3. knownVoltages (nodes tied to ground via independent V not in S,
  //    including zero-value DC V=0 sources from theveninAc).
  final vAdj = <String, List<(String, Complex, String)>>{};
  for (final element in elements) {
    if (element.type == ElementType.v &&
        !unknownVoltageSources.contains(element.id)) {
      final a = element.nodes[0];
      final b = element.nodes[1];
      final vp = _sourcePhasor(element);
      vAdj.putIfAbsent(b, () => []).add((a, vp, element.id));
      vAdj.putIfAbsent(a, () => []).add((b, _cleanZ(-vp), element.id));
    }
  }
  final knownValues = <String, Complex>{ground: Complex.zero};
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
        knownValues[next] = _cleanZ(curV + delta);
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
      AcExplanationStep(
        kind: AcStepKind.knownVoltages,
        nodes: knownNodes,
        elements: orderedKnownElements,
        equations: [
          for (final node in knownNodes)
            AcEquation(
              left: [AcNodeVoltageTerm(Complex.one, node)],
              right: [AcConstantTerm(knownValues[node]!)],
            ),
        ],
      ),
    );
  }

  // 4. controlVariables
  final dependentElements = <Element>[
    for (final e in elements)
      if (_isDependent(e.type)) e,
  ];
  if (dependentElements.isNotEmpty) {
    final ctrlEquations = <AcEquation>[];
    for (final element in dependentElements) {
      final control = element.control!;
      if (control.isVoltage) {
        final ctrl = control.voltage!;
        ctrlEquations.add(
          AcEquation(
            left: voltageDiffTerms(ctrl[0], ctrl[1], Complex.one),
            right: [
              AcConstantTerm(
                _cleanZ(
                  (solution.nodeVoltages[ctrl[0]] ?? Complex.zero) -
                      (solution.nodeVoltages[ctrl[1]] ?? Complex.zero),
                ),
              ),
            ],
          ),
        );
      } else {
        ctrlEquations.add(
          AcEquation(
            left: currentExpr(control.current!, Complex.one),
            right: [
              AcConstantTerm(
                solution.elementCurrents[control.current!] ?? Complex.zero,
              ),
            ],
          ),
        );
      }
    }
    steps.add(
      AcExplanationStep(
        kind: AcStepKind.controlVariables,
        elements: [for (final e in dependentElements) e.id],
        equations: ctrlEquations,
      ),
    );
  }

  // 5. opampIdeal (one per op-amp)
  final opampIdealEquations = <AcEquation>[];
  for (final element in elements) {
    if (element.type != ElementType.opamp) {
      continue;
    }
    final inp = element.nodes[0];
    final inn = element.nodes[1];
    final eq = AcEquation(
      left: voltageDiffTerms(inp, ground, Complex.one),
      right: voltageDiffTerms(inn, ground, Complex.one),
    );
    opampIdealEquations.add(eq);
    steps.add(
      AcExplanationStep(
        kind: AcStepKind.opampIdeal,
        nodes: List<String>.from(element.nodes),
        elements: [element.id],
        equations: [eq],
      ),
    );
  }

  // 6. supernode (groups of 2+ nodes without ground)
  for (final group in nonGroundGroups) {
    if (group.length < 2) {
      continue;
    }
    final groupSet = group.toSet();
    final internalElements = <Element>[
      for (final e in elements)
        if (_isAcVoltageType(e.type) &&
            !unknownVoltageSources.contains(e.id) &&
            groupSet.contains(e.nodes[0]) &&
            groupSet.contains(e.nodes[1]))
          e,
    ];
    steps.add(
      AcExplanationStep(
        kind: AcStepKind.supernode,
        nodes: group,
        elements: [for (final e in internalElements) e.id],
      ),
    );
  }

  // 7. kcl (one per group without ground)
  final kclEquations = <AcEquation>[];
  for (final group in nonGroundGroups) {
    final groupSet = group.toSet();
    final terms = <AcTerm>[];
    final boundaryElements = <String>[];
    for (final element in elements) {
      if (element.type == ElementType.opamp) {
        continue;
      }
      final aIn = groupSet.contains(element.nodes[0]);
      final bIn = groupSet.contains(element.nodes[1]);
      if (aIn == bIn) {
        continue;
      }
      boundaryElements.add(element.id);
      final sign = aIn ? Complex.one : -Complex.one;
      terms.addAll(currentExpr(element.id, sign));
    }
    final eq = AcEquation(
      left: terms.isEmpty ? const [AcConstantTerm(Complex.zero)] : terms,
      right: const [AcConstantTerm(Complex.zero)],
    );
    kclEquations.add(eq);
    steps.add(
      AcExplanationStep(
        kind: AcStepKind.kcl,
        nodes: group,
        elements: boundaryElements,
        equations: [eq],
      ),
    );
  }

  // 8. constraint (one per AC voltage-type element: v, vcvs, ccvs)
  final constraintEquations = <AcEquation>[];
  for (final element in elements) {
    if (!_isAcVoltageType(element.type)) {
      continue;
    }
    final eq = constraintEquation(element);
    constraintEquations.add(eq);
    steps.add(
      AcExplanationStep(
        kind: AcStepKind.constraint,
        nodes: List<String>.from(element.nodes),
        elements: [element.id],
        equations: [eq],
      ),
    );
  }

  // 9. solution
  final cycleEquations = <AcEquation>[
    for (final element in elements)
      if (cycleBreakers.contains(element.id))
        AcEquation(
          left: [AcUnknownCurrentTerm(Complex.one, element.id)],
          right: currentExpr(
            element.control!.current!,
            Complex(element.value),
          ),
        ),
  ];
  final systemEquations = <AcEquation>[
    ...opampIdealEquations,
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
      AcExplanationStep(
        kind: AcStepKind.solution,
        nodes: nonGroundNodes,
        elements: unknownCurrentElements,
        equations: systemEquations,
      ),
    );
  }

  // 10. opampOutput (one per op-amp, after solution)
  for (final element in elements) {
    if (element.type != ElementType.opamp) {
      continue;
    }
    final out = element.nodes[2];
    final rightTerms = <AcTerm>[];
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
        rightTerms.addAll(currentExpr(other.id, Complex.one));
      } else if (b == out) {
        rightTerms.addAll(currentExpr(other.id, -Complex.one));
      }
    }
    final eq = AcEquation(
      left: [AcUnknownCurrentTerm(Complex.one, element.id)],
      right:
          rightTerms.isEmpty ? const [AcConstantTerm(Complex.zero)] : rightTerms,
    );
    steps.add(
      AcExplanationStep(
        kind: AcStepKind.opampOutput,
        nodes: [out],
        elements: [element.id],
        equations: [eq],
      ),
    );
  }

  // 11. results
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

    steps.add(
      AcExplanationStep(
        kind: AcStepKind.results,
        nodes: hasValueQueries
            ? allNodes.where(queriedNodes.contains).toList()
            : allNodes,
        elements: hasValueQueries
            ? [
                for (final e in elements)
                  if (queriedElements.contains(e.id)) e.id,
              ]
            : [for (final e in elements) e.id],
      ),
    );
  }

  return AcExplanation(
    netlist: netlist,
    solution: solution,
    omega: omega,
    frequency: frequency,
    steps: steps,
    unknownCurrentElements: unknownCurrentElements,
  );
}
