import 'package:circuit_app/utils/equation_formatter.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatEngineering', () {
    test('formats zero and negative zero cleanly', () {
      expect(formatEngineering(0, 'V'), '0 V');
      expect(formatEngineering(-0.0, 'A'), '0 A');
      expect(formatEngineering(1e-18, 'W'), '0 W');
    });

    test('formats SI prefixes across magnitudes', () {
      expect(formatResistance(2000), '2 kΩ');
      expect(formatResistance(4700000), '4.7 MΩ');
      expect(formatCurrent(0.005), '5 mA');
      expect(formatCurrent(0.000012), '12 µA');
      expect(formatCurrent(2.5e-9), '2.5 nA');
      expect(formatVoltage(12), '12 V');
      expect(formatVoltage(-3.33333), '-3.333 V');
    });
  });

  group('formatTerm and formatEquation', () {
    test('formats all Term subclasses', () {
      expect(formatTerm(const Constant(12)), '12');
      expect(formatTerm(const Constant(-0.005)), '−0.005');
      expect(formatTerm(const NodeVoltage(1, '1')), 'V1');
      expect(formatTerm(const NodeVoltage(-2.5, '2')), '−2.5·V2');
      expect(
        formatTerm(
          const ResistorCurrent(
            coef: 1,
            from: '1',
            to: '2',
            elementId: 'R1',
          ),
        ),
        '(V1 − V2)/R1',
      );
      expect(formatTerm(const UnknownCurrent(-1, 'V1')), '−I(V1)');
      expect(formatTerm(const UnknownCurrent(3, 'E1')), '3·I(E1)');
      expect(formatTerm(const ControlVariable('F1')), 'Ctrl(F1)');
    });

    test('formats multi-term equations with proper signs', () {
      final eq = Equation(
        left: const [
          ResistorCurrent(from: '1', to: '0', elementId: 'R1'),
          ResistorCurrent(coef: -1, from: '2', to: '1', elementId: 'R2'),
          Constant(-0.004),
        ],
        right: const [Constant(0)],
      );
      expect(
        formatEquation(eq),
        '(V1 − V0)/R1 − (V2 − V1)/R2 − 0.004 = 0',
      );
    });
  });

  group('Persian labels and errors', () {
    test('maps every StepKind to a non-empty Persian title and description', () {
      for (final kind in StepKind.values) {
        expect(stepKindTitle(kind).trim(), isNotEmpty);
        expect(stepKindDescription(kind).trim(), isNotEmpty);
      }
    });

    test('maps every CircuitError subclass to a Persian message', () {
      final errors = [
        NoGround('0'),
        FloatingNode(const ['2']),
        VoltageSourceLoop(const ['V1', 'V2']),
        CurrentSourceCutset(const ['1', 'I1']),
        SingularCircuit(const ['1']),
        MissingValue(const ['R1', 'V1']),
        NoEquivalent(const ['1', '0']),
        const FormatException('bad input'),
      ];
      for (final err in errors) {
        final info = describeCircuitError(err);
        expect(info.title.trim(), isNotEmpty);
        expect(info.message.trim(), isNotEmpty);
      }
      expect(formatPartValue(PartType.r, null), '?');
      expect(formatPartValue(PartType.gnd, null), isEmpty);
    });
  });
}
