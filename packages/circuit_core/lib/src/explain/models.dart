import '../model/json_helpers.dart';
import '../model/solution.dart';

enum StepKind {
  reference,
  dcSteadyState,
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

sealed class Term {
  const Term();
}

final class Constant extends Term {
  const Constant(this.value);

  final double value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is Constant && other.value == value);

  @override
  int get hashCode => Object.hash(Constant, value);

  @override
  String toString() => 'Constant($value)';
}

final class NodeVoltage extends Term {
  const NodeVoltage(this.coef, this.node);

  final double coef;
  final String node;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NodeVoltage && other.coef == coef && other.node == node);

  @override
  int get hashCode => Object.hash(NodeVoltage, coef, node);

  @override
  String toString() => 'NodeVoltage($coef, $node)';
}

final class ResistorCurrent extends Term {
  const ResistorCurrent({
    this.coef = 1.0,
    required this.from,
    required this.to,
    required this.elementId,
  });

  final double coef;
  final String from;
  final String to;
  final String elementId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ResistorCurrent &&
          other.coef == coef &&
          other.from == from &&
          other.to == to &&
          other.elementId == elementId);

  @override
  int get hashCode => Object.hash(ResistorCurrent, coef, from, to, elementId);

  @override
  String toString() => 'ResistorCurrent($coef, $from, $to, $elementId)';
}

final class UnknownCurrent extends Term {
  const UnknownCurrent(this.coef, this.elementId);

  final double coef;
  final String elementId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is UnknownCurrent &&
          other.coef == coef &&
          other.elementId == elementId);

  @override
  int get hashCode => Object.hash(UnknownCurrent, coef, elementId);

  @override
  String toString() => 'UnknownCurrent($coef, $elementId)';
}

final class ControlVariable extends Term {
  const ControlVariable(this.elementId);

  final String elementId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ControlVariable && other.elementId == elementId);

  @override
  int get hashCode => Object.hash(ControlVariable, elementId);

  @override
  String toString() => 'ControlVariable($elementId)';
}

class Equation {
  Equation({
    required List<Term> left,
    required List<Term> right,
  })  : left = List<Term>.unmodifiable(left),
        right = List<Term>.unmodifiable(right);

  final List<Term> left;
  final List<Term> right;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Equation &&
          listEquals(other.left, left) &&
          listEquals(other.right, right));

  @override
  int get hashCode => Object.hash(Object.hashAll(left), Object.hashAll(right));

  @override
  String toString() => 'Equation(left: $left, right: $right)';
}

class ExplainStep {
  ExplainStep({
    required this.kind,
    List<String> nodes = const [],
    List<String> elements = const [],
    List<Equation> equations = const [],
  })  : nodes = List<String>.unmodifiable(nodes),
        elements = List<String>.unmodifiable(elements),
        equations = List<Equation>.unmodifiable(equations);

  final StepKind kind;
  final List<String> nodes;
  final List<String> elements;
  final List<Equation> equations;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ExplainStep &&
          other.kind == kind &&
          listEquals(other.nodes, nodes) &&
          listEquals(other.elements, elements) &&
          listEquals(other.equations, equations));

  @override
  int get hashCode => Object.hash(
        kind,
        Object.hashAll(nodes),
        Object.hashAll(elements),
        Object.hashAll(equations),
      );

  @override
  String toString() => 'ExplainStep(kind: ${kind.name}, nodes: $nodes, '
      'elements: $elements, equations: $equations)';
}

class Explanation {
  Explanation({
    required List<ExplainStep> steps,
    required this.solution,
  }) : steps = List<ExplainStep>.unmodifiable(steps);

  final List<ExplainStep> steps;
  final Solution solution;
}
