import 'package:circuit_core/circuit_core.dart';

import '../utils/equation_formatter.dart';

/// Operating domain of a [CircuitAnalysisResult].
enum AnalysisMode { dc, ac }

/// Holds the result of converting, solving, explaining, and answering queries
/// for a v2/v3 [Schematic].
class CircuitAnalysisResult {
  const CircuitAnalysisResult._({
    this.mode = AnalysisMode.dc,
    this.conversion,
    this.explanation,
    this.acSolution,
    this.acExplanation,
    this.explainError,
    this.queryAnswers = const [],
    this.queryErrorTitle,
    this.queryErrorMessage,
    this.queryErrorIds = const [],
    this.errorTitle,
    this.errorMessage,
    this.involvedIds = const [],
    this.missingValueIds = const [],
    this.missingControlIds = const [],
    this.warnings = const [],
  });

  factory CircuitAnalysisResult.analyze(Schematic schematic) {
    if (schematic.parts.isEmpty) {
      return const CircuitAnalysisResult._(
        errorTitle: 'مدار خالی است',
        errorMessage: 'حداقل یک المان و یک گره زمین به طرحواره اضافه کنید.',
      );
    }

    final missingValueIds = schematic.missingValueIds;
    final missingControlIds = schematic.missingControlIds;

    final ConversionResult conversion;
    try {
      conversion = toNetlist(schematic);
    } catch (error) {
      final info = describeCircuitError(error);
      return CircuitAnalysisResult._(
        errorTitle: info.title,
        errorMessage: info.message,
        involvedIds: info.involvedIds,
        missingValueIds: missingValueIds,
        missingControlIds: missingControlIds,
      );
    }

    final isAc = conversion.netlist.elements.any((e) => e.ac != null);
    if (isAc) {
      AcSolution? acSolution;
      AcExplanation? acExplanation;
      CircuitError? explainError;
      String? errorTitle;
      String? errorMessage;
      List<String> involvedIds = const [];
      var warnings = const <CircuitWarning>[];

      try {
        acSolution = solveAc(conversion.netlist);
        warnings = circuitWarnings(conversion.netlist);
      } catch (error) {
        final info = describeCircuitError(error);
        errorTitle = info.title;
        errorMessage = info.message;
        involvedIds = info.involvedIds;
      }

      if (acSolution != null) {
        try {
          acExplanation = explainAc(conversion.netlist);
        } on ExplainNotSupported catch (error) {
          explainError = error;
        }
      }

      return CircuitAnalysisResult._(
        mode: AnalysisMode.ac,
        conversion: conversion,
        acSolution: acSolution,
        acExplanation: acExplanation,
        explainError: explainError,
        errorTitle: errorTitle,
        errorMessage: errorMessage,
        involvedIds: involvedIds,
        warnings: warnings,
      );
    }

    Explanation? explanation;
    String? errorTitle;
    String? errorMessage;
    List<String> involvedIds = const [];

    try {
      explanation = explain(conversion.netlist);
    } catch (error) {
      final info = describeCircuitError(error);
      errorTitle = info.title;
      errorMessage = info.message;
      involvedIds = info.involvedIds;
    }

    var queryAnswers = const <QueryAnswer>[];
    String? queryErrorTitle;
    String? queryErrorMessage;
    List<String> queryErrorIds = const [];

    if (conversion.netlist.queries.isNotEmpty) {
      try {
        queryAnswers = answer(conversion.netlist);
      } catch (error) {
        final info = describeCircuitError(error);
        queryErrorTitle = info.title;
        queryErrorMessage = info.message;
        queryErrorIds = info.involvedIds;
      }
    }

    var warnings = const <CircuitWarning>[];
    if (explanation != null) {
      warnings = circuitWarnings(conversion.netlist);
    }

    return CircuitAnalysisResult._(
      mode: AnalysisMode.dc,
      conversion: conversion,
      explanation: explanation,
      queryAnswers: queryAnswers,
      queryErrorTitle: queryErrorTitle,
      queryErrorMessage: queryErrorMessage,
      queryErrorIds: queryErrorIds,
      errorTitle: errorTitle,
      errorMessage: errorMessage,
      involvedIds: involvedIds,
      warnings: warnings,
    );
  }

  final AnalysisMode mode;
  final ConversionResult? conversion;
  final Explanation? explanation;
  final AcSolution? acSolution;
  final AcExplanation? acExplanation;
  final CircuitError? explainError;
  final List<QueryAnswer> queryAnswers;
  final String? queryErrorTitle;
  final String? queryErrorMessage;
  final List<String> queryErrorIds;
  final String? errorTitle;
  final String? errorMessage;
  final List<String> involvedIds;
  final List<String> missingValueIds;
  final List<String> missingControlIds;
  final List<CircuitWarning> warnings;

  Set<String> get positiveFeedbackIds => {
    for (final w in warnings)
      if (w is PositiveFeedback) w.opampId,
  };

  bool get isValid => mode == AnalysisMode.ac
      ? (acSolution != null && conversion != null)
      : (explanation != null && conversion != null);
  Solution? get solution => explanation?.solution;
  Netlist? get netlist => conversion?.netlist;

  double get totalPower {
    final sol = solution;
    if (sol == null) return 0.0;
    return sol.elementPowers.values.fold<double>(0.0, (sum, p) => sum + p);
  }

  double get maxAbsPower {
    final sol = solution;
    if (sol == null || sol.elementPowers.isEmpty) return 0.0;
    return sol.elementPowers.values
        .map((p) => p.abs())
        .reduce((a, b) => a > b ? a : b);
  }

  bool get isPowerBalanced {
    final ref = maxAbsPower;
    if (ref == 0.0) return totalPower.abs() < 1e-12;
    return totalPower.abs() <= ref * 1e-6 + 1e-12;
  }
}
