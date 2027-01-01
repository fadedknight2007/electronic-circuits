import '../model/json_helpers.dart';
import '../model/netlist.dart';
import '../solver/ac_mna.dart';
import '../solver/complex.dart';

/// Ordered step kinds emitted by `explainAc`.
enum AcStepKind {
  phasorTransform,
  reference,
  knownVoltages,
  controlVariables,
  opampIdeal,
  supernode,
  kcl,
  constraint,
  solution,
  opampOutput,
  results,
}

/// Sealed complex linear term used inside [AcEquation].
sealed class AcTerm {
  const AcTerm();

  Complex evaluate(AcSolution solution);
}

final class AcNodeVoltageTerm extends AcTerm {
  const AcNodeVoltageTerm(this.coeff, this.node);

  final Complex coeff;
  final String node;

  @override
  Complex evaluate(AcSolution solution) =>
      coeff * (solution.nodeVoltages[node] ?? Complex.zero);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AcNodeVoltageTerm &&
          other.coeff == coeff &&
          other.node == node);

  @override
  int get hashCode => Object.hash(AcNodeVoltageTerm, coeff, node);

  @override
  String toString() => 'AcNodeVoltageTerm($coeff, $node)';
}

final class AcUnknownCurrentTerm extends AcTerm {
  const AcUnknownCurrentTerm(this.coeff, this.elementId);

  final Complex coeff;
  final String elementId;

  @override
  Complex evaluate(AcSolution solution) =>
      coeff * (solution.elementCurrents[elementId] ?? Complex.zero);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AcUnknownCurrentTerm &&
          other.coeff == coeff &&
          other.elementId == elementId);

  @override
  int get hashCode => Object.hash(AcUnknownCurrentTerm, coeff, elementId);

  @override
  String toString() => 'AcUnknownCurrentTerm($coeff, $elementId)';
}

final class AcConstantTerm extends AcTerm {
  const AcConstantTerm(this.value);

  final Complex value;

  @override
  Complex evaluate(AcSolution solution) => value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AcConstantTerm && other.value == value);

  @override
  int get hashCode => Object.hash(AcConstantTerm, value);

  @override
  String toString() => 'AcConstantTerm($value)';
}

class AcEquation {
  AcEquation({
    required List<AcTerm> left,
    required List<AcTerm> right,
  })  : left = List<AcTerm>.unmodifiable(left),
        right = List<AcTerm>.unmodifiable(right);

  final List<AcTerm> left;
  final List<AcTerm> right;

  Complex evaluateLeft(AcSolution solution) => left.fold<Complex>(
        Complex.zero,
        (sum, term) => sum + term.evaluate(solution),
      );

  Complex evaluateRight(AcSolution solution) => right.fold<Complex>(
        Complex.zero,
        (sum, term) => sum + term.evaluate(solution),
      );

  Complex residual(AcSolution solution) =>
      evaluateLeft(solution) - evaluateRight(solution);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AcEquation &&
          listEquals(other.left, left) &&
          listEquals(other.right, right));

  @override
  int get hashCode => Object.hash(Object.hashAll(left), Object.hashAll(right));

  @override
  String toString() => 'AcEquation(left: $left, right: $right)';
}

/// Structured impedance entry for a reactive element (`C` or `L`) in
/// [AcStepKind.phasorTransform].
class ImpedanceEntry {
  const ImpedanceEntry({
    required this.elementId,
    required this.type,
    required this.value,
    required this.impedance,
  });

  final String elementId;
  final ElementType type;
  final double value;
  final Complex impedance;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ImpedanceEntry &&
          other.elementId == elementId &&
          other.type == type &&
          other.value == value &&
          other.impedance == impedance);

  @override
  int get hashCode => Object.hash(elementId, type, value, impedance);
}

/// Structured phasor source entry for an independent `ac` source in
/// [AcStepKind.phasorTransform].
class PhasorSourceEntry {
  const PhasorSourceEntry({
    required this.elementId,
    required this.type,
    required this.amplitude,
    required this.phaseDeg,
    required this.phasor,
  });

  final String elementId;
  final ElementType type;
  final double amplitude;
  final double phaseDeg;
  final Complex phasor;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PhasorSourceEntry &&
          other.elementId == elementId &&
          other.type == type &&
          other.amplitude == amplitude &&
          other.phaseDeg == phaseDeg &&
          other.phasor == phasor);

  @override
  int get hashCode => Object.hash(elementId, type, amplitude, phaseDeg, phasor);
}

class AcExplanationStep {
  AcExplanationStep({
    required this.kind,
    List<String> nodes = const [],
    List<String> elements = const [],
    List<AcEquation> equations = const [],
    List<ImpedanceEntry> impedances = const [],
    List<PhasorSourceEntry> phasorSources = const [],
  })  : nodes = List<String>.unmodifiable(nodes),
        elements = List<String>.unmodifiable(elements),
        equations = List<AcEquation>.unmodifiable(equations),
        impedances = List<ImpedanceEntry>.unmodifiable(impedances),
        phasorSources = List<PhasorSourceEntry>.unmodifiable(phasorSources);

  final AcStepKind kind;
  final List<String> nodes;
  final List<String> elements;
  final List<AcEquation> equations;
  final List<ImpedanceEntry> impedances;
  final List<PhasorSourceEntry> phasorSources;

  @override
  String toString() => 'AcExplanationStep(kind: ${kind.name}, nodes: $nodes, '
      'elements: $elements, equations: $equations)';
}

class AcExplanation {
  AcExplanation({
    required this.netlist,
    required this.solution,
    required this.omega,
    required this.frequency,
    required List<AcExplanationStep> steps,
    required List<String> unknownCurrentElements,
  })  : steps = List<AcExplanationStep>.unmodifiable(steps),
        unknownCurrentElements =
            List<String>.unmodifiable(unknownCurrentElements);

  final Netlist netlist;
  final AcSolution solution;
  final double omega;
  final AcFrequency frequency;
  final List<AcExplanationStep> steps;
  final List<String> unknownCurrentElements;
}
