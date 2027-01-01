import '../model/json_helpers.dart';
import '../model/netlist.dart';
import '../model/query.dart';
import '../model/solution.dart';
import 'ac_mna.dart';
import 'complex.dart';
import 'mna.dart';
import 'validation.dart';

class TheveninResult {
  const TheveninResult({
    required this.vth,
    required this.isc,
    required this.rth,
    required this.openCircuit,
    required this.shortCircuit,
    required this.testSource,
  });

  final double? vth;
  final double? isc;
  final double? rth;
  final Netlist openCircuit;
  final Netlist shortCircuit;
  final Netlist testSource;

  @override
  String toString() => 'TheveninResult(vth: $vth, isc: $isc, rth: $rth)';
}

sealed class QueryAnswer {
  const QueryAnswer();
}

final class VoltageAnswer extends QueryAnswer {
  VoltageAnswer({
    required List<String> between,
    required this.voltage,
  }) : between = List<String>.unmodifiable(between);

  final List<String> between;
  final double voltage;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VoltageAnswer &&
          listEquals(other.between, between) &&
          other.voltage == voltage);

  @override
  int get hashCode => Object.hash(Object.hashAll(between), voltage);

  @override
  String toString() => 'VoltageAnswer(between: $between, voltage: $voltage)';
}

final class CurrentAnswer extends QueryAnswer {
  const CurrentAnswer({
    required this.element,
    required this.current,
  });

  final String element;
  final double current;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CurrentAnswer &&
          other.element == element &&
          other.current == current);

  @override
  int get hashCode => Object.hash(element, current);

  @override
  String toString() => 'CurrentAnswer(element: $element, current: $current)';
}

final class PowerAnswer extends QueryAnswer {
  const PowerAnswer({
    required this.element,
    required this.power,
  });

  final String element;
  final double power;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PowerAnswer &&
          other.element == element &&
          other.power == power);

  @override
  int get hashCode => Object.hash(element, power);

  @override
  String toString() => 'PowerAnswer(element: $element, power: $power)';
}

final class TheveninAnswer extends QueryAnswer {
  TheveninAnswer({
    required List<String> port,
    required List<String> exclude,
    required this.result,
  })  : port = List<String>.unmodifiable(port),
        exclude = List<String>.unmodifiable(exclude);

  final List<String> port;
  final List<String> exclude;
  final TheveninResult result;

  double? get vth => result.vth;
  double? get isc => result.isc;
  double? get rth => result.rth;

  @override
  String toString() => 'TheveninAnswer(port: $port, exclude: $exclude, '
      'vth: $vth, isc: $isc, rth: $rth)';
}

final class NortonAnswer extends QueryAnswer {
  NortonAnswer({
    required List<String> port,
    required List<String> exclude,
    required this.isc,
    required this.rth,
    required this.result,
  })  : port = List<String>.unmodifiable(port),
        exclude = List<String>.unmodifiable(exclude);

  final List<String> port;
  final List<String> exclude;
  final double? isc;
  final double? rth;
  final TheveninResult result;

  @override
  String toString() => 'NortonAnswer(port: $port, exclude: $exclude, '
      'isc: $isc, rth: $rth)';
}

double _cleanZero(double value) => value == 0.0 ? 0.0 : value;

Solution? _trySolve(Netlist netlist) {
  try {
    return solve(netlist);
  } on SingularCircuit {
    return null;
  } on VoltageSourceLoop {
    return null;
  } on CurrentSourceCutset {
    return null;
  } on CapacitorCutset {
    return null;
  }
}

/// Computes the DC Thevenin and Norton equivalents across port ([plus], [minus])
/// after removing any elements in [exclude].
TheveninResult thevenin(
  Netlist n, {
  required String plus,
  required String minus,
  Set<String> exclude = const {},
}) {
  final remaining = <Element>[
    for (final element in n.elements)
      if (!exclude.contains(element.id)) element,
  ];

  final remainingNodes = <String>{};
  for (final element in remaining) {
    remainingNodes.addAll(element.nodes);
  }

  for (final element in remaining) {
    final control = element.control;
    if (control != null && control.isCurrent) {
      final ref = control.current!;
      if (exclude.contains(ref)) {
        throw FormatException(
          'Control current reference "$ref" in element "${element.id}" '
          'was excluded.',
        );
      }
    }
    if (control != null && control.isVoltage) {
      for (final node in control.voltage!) {
        if (node != n.ground && !remainingNodes.contains(node)) {
          throw FormatException(
            'Control voltage node "$node" in element "${element.id}" '
            'has no remaining elements.',
          );
        }
      }
    }
  }

  if (!remainingNodes.contains(plus)) {
    throw FormatException(
      'Port node "$plus" has no remaining elements after exclusions.',
    );
  }
  if (!remainingNodes.contains(minus)) {
    throw FormatException(
      'Port node "$minus" has no remaining elements after exclusions.',
    );
  }

  final openCircuit = Netlist(
    ground: n.ground,
    elements: remaining,
    acFrequency: n.acFrequency,
  );

  final shortCircuit = Netlist(
    ground: n.ground,
    elements: [
      ...remaining,
      internalElement(
        id: '__isc',
        type: ElementType.v,
        nodes: [plus, minus],
        value: 0.0,
      ),
    ],
    acFrequency: n.acFrequency,
  );

  final zeroedElements = <Element>[
    for (final element in remaining)
      if (element.type == ElementType.v || element.type == ElementType.i)
        Element(
          id: element.id,
          type: element.type,
          nodes: element.nodes,
          value: 0.0,
          control: element.control,
        )
      else
        element,
  ];

  final testSource = Netlist(
    ground: n.ground,
    elements: [
      ...zeroedElements,
      internalElement(
        id: '__test',
        type: ElementType.i,
        nodes: [minus, plus],
        value: 1.0,
      ),
    ],
    acFrequency: n.acFrequency,
  );

  final openSol = _trySolve(openCircuit);
  final shortSol = _trySolve(shortCircuit);
  final testSol = _trySolve(testSource);

  final vth = openSol == null
      ? null
      : _cleanZero(openSol.nodeVoltages[plus]! - openSol.nodeVoltages[minus]!);
  final isc =
      shortSol == null ? null : _cleanZero(shortSol.elementCurrents['__isc']!);
  final rth = testSol == null
      ? null
      : _cleanZero(testSol.nodeVoltages[plus]! - testSol.nodeVoltages[minus]!);

  if (vth == null && isc == null) {
    throw NoEquivalent([plus, minus]);
  }

  return TheveninResult(
    vth: vth,
    isc: isc,
    rth: rth,
    openCircuit: openCircuit,
    shortCircuit: shortCircuit,
    testSource: testSource,
  );
}

/// Evaluates every query in [n.queries] and returns one [QueryAnswer] per
/// query in order.
List<QueryAnswer> answer(Netlist n) {
  Solution? baseSolution;
  Solution requireBaseSolution() => baseSolution ??= solve(n);

  final answers = <QueryAnswer>[];
  for (final query in n.queries) {
    switch (query) {
      case NetlistVoltageQuery(:final between):
        final sol = requireBaseSolution();
        final v = _cleanZero(
          sol.nodeVoltages[between[0]]! - sol.nodeVoltages[between[1]]!,
        );
        answers.add(VoltageAnswer(between: between, voltage: v));
      case NetlistCurrentQuery(:final element):
        final sol = requireBaseSolution();
        answers.add(
          CurrentAnswer(
            element: element,
            current: sol.elementCurrents[element]!,
          ),
        );
      case NetlistPowerQuery(:final element):
        final sol = requireBaseSolution();
        answers.add(
          PowerAnswer(
            element: element,
            power: sol.elementPowers[element]!,
          ),
        );
      case NetlistTheveninQuery(:final port, :final exclude):
        final result = thevenin(
          n,
          plus: port[0],
          minus: port[1],
          exclude: exclude.toSet(),
        );
        answers.add(
          TheveninAnswer(port: port, exclude: exclude, result: result),
        );
      case NetlistNortonQuery(:final port, :final exclude):
        final result = thevenin(
          n,
          plus: port[0],
          minus: port[1],
          exclude: exclude.toSet(),
        );
        answers.add(
          NortonAnswer(
            port: port,
            exclude: exclude,
            isc: result.isc,
            rth: result.rth,
            result: result,
          ),
        );
    }
  }
  return answers;
}

class TheveninAcResult {
  const TheveninAcResult({
    required this.vth,
    required this.isc,
    required this.zth,
    required this.zLoad,
    required this.pMax,
    required this.openCircuit,
    required this.shortCircuit,
    required this.testSource,
  });

  final Complex? vth;
  final Complex? isc;
  final Complex? zth;
  final Complex? zLoad;
  final double? pMax;
  final Netlist openCircuit;
  final Netlist shortCircuit;
  final Netlist testSource;

  @override
  String toString() =>
      'TheveninAcResult(vth: $vth, isc: $isc, zth: $zth, zLoad: $zLoad, pMax: $pMax)';
}

sealed class AcQueryAnswer {
  const AcQueryAnswer();
}

final class AcVoltageAnswer extends AcQueryAnswer {
  AcVoltageAnswer({
    required List<String> between,
    required this.voltage,
  }) : between = List<String>.unmodifiable(between);

  final List<String> between;
  final Complex voltage;
}

final class AcCurrentAnswer extends AcQueryAnswer {
  const AcCurrentAnswer({
    required this.element,
    required this.current,
  });

  final String element;
  final Complex current;
}

final class AcPowerAnswer extends AcQueryAnswer {
  const AcPowerAnswer({
    required this.element,
    required this.power,
  });

  final String element;
  final Complex power;
}

final class AcTheveninAnswer extends AcQueryAnswer {
  AcTheveninAnswer({
    required List<String> port,
    required List<String> exclude,
    required this.result,
  })  : port = List<String>.unmodifiable(port),
        exclude = List<String>.unmodifiable(exclude);

  final List<String> port;
  final List<String> exclude;
  final TheveninAcResult result;

  Complex? get vth => result.vth;
  Complex? get isc => result.isc;
  Complex? get zth => result.zth;
}

final class AcNortonAnswer extends AcQueryAnswer {
  AcNortonAnswer({
    required List<String> port,
    required List<String> exclude,
    required this.isc,
    required this.zth,
    required this.result,
  })  : port = List<String>.unmodifiable(port),
        exclude = List<String>.unmodifiable(exclude);

  final List<String> port;
  final List<String> exclude;
  final Complex? isc;
  final Complex? zth;
  final TheveninAcResult result;
}

Complex _cleanComplex(Complex z) => Complex(
      z.re == 0.0 ? 0.0 : z.re,
      z.im == 0.0 ? 0.0 : z.im,
    );

AcSolution? _trySolveAc(Netlist netlist) {
  try {
    return solveAc(netlist);
  } on SingularCircuit {
    return null;
  } on VoltageSourceLoop {
    return null;
  } on CurrentSourceCutset {
    return null;
  } on CapacitorCutset {
    return null;
  }
}

/// Computes the AC Thevenin and Norton equivalents (and maximum power transfer
/// load/power when `vth` and `zth` exist and `Re(zth) > 1e-9`) across port
/// ([plus], [minus]) after removing any elements in [exclude].
TheveninAcResult theveninAc(
  Netlist n, {
  required String plus,
  required String minus,
  Set<String> exclude = const {},
}) {
  final remaining = <Element>[
    for (final element in n.elements)
      if (!exclude.contains(element.id)) element,
  ];

  final remainingNodes = <String>{};
  for (final element in remaining) {
    remainingNodes.addAll(element.nodes);
  }

  for (final element in remaining) {
    final control = element.control;
    if (control != null && control.isCurrent) {
      final ref = control.current!;
      if (exclude.contains(ref)) {
        throw FormatException(
          'Control current reference "$ref" in element "${element.id}" '
          'was excluded.',
        );
      }
    }
    if (control != null && control.isVoltage) {
      for (final node in control.voltage!) {
        if (node != n.ground && !remainingNodes.contains(node)) {
          throw FormatException(
            'Control voltage node "$node" in element "${element.id}" '
            'has no remaining elements.',
          );
        }
      }
    }
  }

  if (!remainingNodes.contains(plus)) {
    throw FormatException(
      'Port node "$plus" has no remaining elements after exclusions.',
    );
  }
  if (!remainingNodes.contains(minus)) {
    throw FormatException(
      'Port node "$minus" has no remaining elements after exclusions.',
    );
  }

  final openCircuit = Netlist(
    ground: n.ground,
    elements: remaining,
    acFrequency: n.acFrequency,
  );

  final shortCircuit = Netlist(
    ground: n.ground,
    elements: [
      ...remaining,
      internalElement(
        id: '__isc',
        type: ElementType.v,
        nodes: [plus, minus],
        value: 0.0,
      ),
    ],
    acFrequency: n.acFrequency,
  );

  final zeroedElements = <Element>[
    for (final element in remaining)
      if (element.type == ElementType.v || element.type == ElementType.i)
        Element(
          id: element.id,
          type: element.type,
          nodes: element.nodes,
          value: 0.0,
          control: element.control,
        )
      else
        element,
  ];

  final testSource = Netlist(
    ground: n.ground,
    elements: [
      ...zeroedElements,
      internalElement(
        id: '__test',
        type: ElementType.i,
        nodes: [minus, plus],
        value: 0.0,
        ac: AcSource(amplitude: 1.0, phaseDeg: 0.0),
      ),
    ],
    acFrequency: n.acFrequency,
  );

  final openSol = _trySolveAc(openCircuit);
  final shortSol = _trySolveAc(shortCircuit);
  final testSol = _trySolveAc(testSource);

  final vth = openSol == null
      ? null
      : _cleanComplex(
          openSol.nodeVoltages[plus]! - openSol.nodeVoltages[minus]!,
        );
  final isc =
      shortSol == null ? null : _cleanComplex(shortSol.elementCurrents['__isc']!);
  final zth = testSol == null
      ? null
      : _cleanComplex(
          testSol.nodeVoltages[plus]! - testSol.nodeVoltages[minus]!,
        );

  if (vth == null && isc == null) {
    throw NoEquivalent([plus, minus]);
  }

  final Complex? zLoad;
  final double? pMax;
  if (vth != null && zth != null && zth.re > 1e-9) {
    zLoad = _cleanComplex(zth.conjugate);
    final mag = vth.abs;
    pMax = (mag * mag) / (8.0 * zth.re);
  } else {
    zLoad = null;
    pMax = null;
  }

  return TheveninAcResult(
    vth: vth,
    isc: isc,
    zth: zth,
    zLoad: zLoad,
    pMax: pMax,
    openCircuit: openCircuit,
    shortCircuit: shortCircuit,
    testSource: testSource,
  );
}

/// Evaluates every query in [n.queries] under AC phasor analysis.
List<AcQueryAnswer> answerAc(Netlist n) {
  AcSolution? baseSolution;
  AcSolution requireBaseSolution() => baseSolution ??= solveAc(n);

  final answers = <AcQueryAnswer>[];
  for (final query in n.queries) {
    switch (query) {
      case NetlistVoltageQuery(:final between):
        final sol = requireBaseSolution();
        final v = _cleanComplex(
          sol.nodeVoltages[between[0]]! - sol.nodeVoltages[between[1]]!,
        );
        answers.add(AcVoltageAnswer(between: between, voltage: v));
      case NetlistCurrentQuery(:final element):
        final sol = requireBaseSolution();
        answers.add(
          AcCurrentAnswer(
            element: element,
            current: sol.elementCurrents[element]!,
          ),
        );
      case NetlistPowerQuery(:final element):
        final sol = requireBaseSolution();
        answers.add(
          AcPowerAnswer(
            element: element,
            power: sol.elementPowers[element]!,
          ),
        );
      case NetlistTheveninQuery(:final port, :final exclude):
        final result = theveninAc(
          n,
          plus: port[0],
          minus: port[1],
          exclude: exclude.toSet(),
        );
        answers.add(
          AcTheveninAnswer(port: port, exclude: exclude, result: result),
        );
      case NetlistNortonQuery(:final port, :final exclude):
        final result = theveninAc(
          n,
          plus: port[0],
          minus: port[1],
          exclude: exclude.toSet(),
        );
        answers.add(
          AcNortonAnswer(
            port: port,
            exclude: exclude,
            isc: result.isc,
            zth: result.zth,
            result: result,
          ),
        );
    }
  }
  return answers;
}
