import 'package:circuit_core/circuit_core.dart';

import '../utils/equation_formatter.dart';

/// Holds the result of converting, solving, and explaining a [Schematic].
class CircuitAnalysisResult {
  const CircuitAnalysisResult._({
    this.conversion,
    this.explanation,
    this.errorTitle,
    this.errorMessage,
    this.involvedIds = const [],
  });

  factory CircuitAnalysisResult.analyze(Schematic schematic) {
    if (schematic.parts.isEmpty) {
      return const CircuitAnalysisResult._(
        errorTitle: 'مدار خالی است',
        errorMessage: 'حداقل یک المان و یک گره زمین به طرحواره اضافه کنید.',
      );
    }

    try {
      final conversion = toNetlist(schematic);
      final explanation = explain(conversion.netlist);
      return CircuitAnalysisResult._(
        conversion: conversion,
        explanation: explanation,
      );
    } catch (error) {
      final info = describeCircuitError(error);
      return CircuitAnalysisResult._(
        errorTitle: info.title,
        errorMessage: info.message,
        involvedIds: info.involvedIds,
      );
    }
  }

  final ConversionResult? conversion;
  final Explanation? explanation;
  final String? errorTitle;
  final String? errorMessage;
  final List<String> involvedIds;

  bool get isValid => explanation != null && conversion != null;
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
