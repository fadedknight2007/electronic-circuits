import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all sample circuits convert, solve, explain, and conserve power', () {
    expect(sampleCircuits.length, greaterThanOrEqualTo(4));

    for (final preset in sampleCircuits) {
      final result = CircuitAnalysisResult.analyze(preset.schematic);
      expect(
        result.isValid,
        isTrue,
        reason: '${preset.id} failed: ${result.errorTitle} - ${result.errorMessage}',
      );
      if (result.mode == AnalysisMode.ac) {
        expect(result.acSolution, isNotNull, reason: '${preset.id} acSolution');
        expect(
          result.acExplanation!.steps,
          isNotEmpty,
          reason: '${preset.id} acExplanation steps',
        );
        expect(
          result.totalComplexPower.re.abs(),
          lessThan(1e-9),
          reason: '${preset.id} ΣP=${result.totalComplexPower.re}',
        );
        expect(
          result.totalComplexPower.im.abs(),
          lessThan(1e-9),
          reason: '${preset.id} ΣQ=${result.totalComplexPower.im}',
        );
        expect(
          result.isAcPowerBalanced,
          isTrue,
          reason: '${preset.id} AC power not balanced',
        );
      } else {
        expect(
          result.isPowerBalanced,
          isTrue,
          reason: '${preset.id} power not balanced: sum=${result.totalPower}',
        );
        expect(result.explanation!.steps, isNotEmpty);
      }

      // JSON round-trip sanity check
      final restored = Schematic.fromJson(preset.schematic.toJson());
      expect(restored, equals(preset.schematic));
    }
  });

  test('voltage divider produces exact expected voltages', () {
    final preset = sampleCircuits.firstWhere((p) => p.id == 'voltage_divider');
    final result = CircuitAnalysisResult.analyze(preset.schematic);
    expect(result.isValid, isTrue);
    final voltages = result.solution!.nodeVoltages;
    expect(voltages['0'], closeTo(0.0, 1e-9));
    expect(voltages['1'], closeTo(12.0, 1e-9));
    expect(voltages['2'], closeTo(8.0, 1e-9));
  });

  test('supernode preset emits a supernode explanation step', () {
    final preset =
        sampleCircuits.firstWhere((p) => p.id == 'supernode_floating_v');
    final result = CircuitAnalysisResult.analyze(preset.schematic);
    expect(result.isValid, isTrue);
    expect(
      result.explanation!.steps.any((s) => s.kind == StepKind.supernode),
      isTrue,
    );
    final voltages = result.solution!.nodeVoltages;
    expect(voltages['1'], closeTo(10.0, 1e-9));
    expect(voltages['2'], closeTo(4.0, 1e-9));
  });

  test('dependent VCVS preset emits controlVariables step and matches gain', () {
    final preset = sampleCircuits.firstWhere((p) => p.id == 'dependent_vcvs');
    final result = CircuitAnalysisResult.analyze(preset.schematic);
    expect(result.isValid, isTrue);
    expect(
      result.explanation!.steps.any((s) => s.kind == StepKind.controlVariables),
      isTrue,
    );
    final voltages = result.solution!.nodeVoltages;
    expect(voltages['2'], closeTo(4.0, 1e-9));
    expect(voltages['3'], closeTo(12.0, 1e-9));
  });

  test('dependent CCCS preset amplifies branch current accurately', () {
    final preset = sampleCircuits.firstWhere((p) => p.id == 'dependent_cccs');
    final result = CircuitAnalysisResult.analyze(preset.schematic);
    expect(result.isValid, isTrue);
    final currents = result.solution!.elementCurrents;
    final voltages = result.solution!.nodeVoltages;
    expect(currents['R1'], closeTo(0.005, 1e-9));
    expect(currents['F1'], closeTo(0.010, 1e-9));
    expect(voltages['3'], closeTo(5.0, 1e-9));
  });

  test('thevenin_divider preset computes exact query answers', () {
    final preset = sampleCircuits.firstWhere((p) => p.id == 'thevenin_divider');
    final result = CircuitAnalysisResult.analyze(preset.schematic);
    expect(result.isValid, isTrue);
    expect(result.queryAnswers.length, 3);

    final vAns = result.queryAnswers[0] as VoltageAnswer;
    expect(vAns.voltage, closeTo(30.0 / 11.0, 1e-9));

    final thAns = result.queryAnswers[1] as TheveninAnswer;
    expect(thAns.vth, closeTo(6.0, 1e-9));
    expect(thAns.isc, closeTo(0.005, 1e-9));
    expect(thAns.rth, closeTo(1200.0, 1e-9));

    final nrAns = result.queryAnswers[2] as NortonAnswer;
    expect(nrAns.isc, closeTo(0.005, 1e-9));
    expect(nrAns.rth, closeTo(1200.0, 1e-9));
  });
}
