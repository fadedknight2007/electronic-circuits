import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/theme/app_theme.dart';
import 'package:circuit_app/widgets/explanation_panel.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Schematic _rcAcSchematic() => Schematic(
      acFrequency: AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec),
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(0, 0), GridPoint(0, 2)],
          ac: AcSource(amplitude: 10, phaseDeg: 0),
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(0, 0), GridPoint(2, 0)],
          value: 1000,
        ),
        SchematicPart(
          id: 'C1',
          type: PartType.c,
          pins: const [GridPoint(2, 0), GridPoint(2, 2)],
          value: 1e-6,
        ),
        SchematicPart(
          id: 'G',
          type: PartType.gnd,
          pins: const [GridPoint(0, 2)],
        ),
      ],
      wires: const [
        [GridPoint(0, 2), GridPoint(2, 2)],
      ],
    );

Schematic _activeFilterSchematic({bool swap = false}) => Schematic(
      acFrequency: AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec),
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(0, 0), GridPoint(0, 4)],
          ac: AcSource(amplitude: 1, phaseDeg: 0),
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(2, 0), GridPoint(4, 0)],
          value: 1000,
        ),
        SchematicPart(
          id: 'RF',
          type: PartType.r,
          pins: const [GridPoint(4, 0), GridPoint(8, 2)],
          value: 10000,
        ),
        SchematicPart(
          id: 'CF',
          type: PartType.c,
          pins: const [GridPoint(4, 0), GridPoint(8, 2)],
          value: 1e-7,
        ),
        SchematicPart(
          id: 'U1',
          type: PartType.opamp,
          pins: swap
              ? const [GridPoint(4, 2), GridPoint(4, 4), GridPoint(8, 2)]
              : const [GridPoint(4, 4), GridPoint(4, 2), GridPoint(8, 2)],
        ),
        SchematicPart(
          id: 'G',
          type: PartType.gnd,
          pins: const [GridPoint(0, 4)],
        ),
      ],
      wires: const [
        [GridPoint(0, 0), GridPoint(2, 0)],
        [GridPoint(0, 4), GridPoint(8, 4)],
        [GridPoint(4, 0), GridPoint(4, 2)],
        [GridPoint(4, 4), GridPoint(4, 4)],
      ],
    );

void main() {
  const warningText =
      'هشدار: فیدبک مثبت تشخیص داده شد؛ این جواب ریاضی در مدار واقعی پایدار نیست.';

  testWidgets('RC AC schematic renders phasorTransform and KCL without overflow',
      (tester) async {
    final analysis = CircuitAnalysisResult.analyze(_rcAcSchematic());
    expect(analysis.mode, AnalysisMode.ac);
    expect(analysis.isValid, isTrue);
    expect(analysis.acSolution, isNotNull);
    expect(analysis.acExplanation, isNotNull);

    for (final (size, scale, brightness) in const [
      (Size(360, 740), 1.3, Brightness.light),
      (Size(360, 740), 1.3, Brightness.dark),
      (Size(1280, 800), 1.0, Brightness.light),
      (Size(1280, 800), 1.0, Brightness.dark),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(brightness),
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: Scaffold(body: ExplanationPanel(analysis: analysis)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تبدیل به حوزه فازور و امپدانس'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('swapped active filter shows positive-feedback warning under opampIdeal',
      (tester) async {
    final analysis = CircuitAnalysisResult.analyze(
      _activeFilterSchematic(swap: true),
    );
    expect(analysis.mode, AnalysisMode.ac);
    expect(analysis.isValid, isTrue);
    expect(analysis.positiveFeedbackIds, equals(const {'U1'}));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(body: ExplanationPanel(analysis: analysis)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text(warningText),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(warningText), findsOneWidget);
  });

  testWidgets('AC CCCS on I(U1) keeps acSolution and shows explainError card',
      (tester) async {
    final s = Schematic(
      acFrequency: AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec),
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(0, 0), GridPoint(0, 4)],
          ac: AcSource(amplitude: 1, phaseDeg: 0),
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(2, 0), GridPoint(4, 0)],
          value: 1000,
        ),
        SchematicPart(
          id: 'RF',
          type: PartType.r,
          pins: const [GridPoint(4, 0), GridPoint(8, 2)],
          value: 1000,
        ),
        SchematicPart(
          id: 'U1',
          type: PartType.opamp,
          pins: const [GridPoint(4, 4), GridPoint(4, 2), GridPoint(8, 2)],
        ),
        SchematicPart(
          id: 'F1',
          type: PartType.cccs,
          pins: const [GridPoint(10, 0), GridPoint(10, 4)],
          value: 2,
          control: SchematicControl.current('U1'),
        ),
        SchematicPart(
          id: 'R2',
          type: PartType.r,
          pins: const [GridPoint(10, 0), GridPoint(10, 4)],
          value: 1000,
        ),
        SchematicPart(
          id: 'G',
          type: PartType.gnd,
          pins: const [GridPoint(0, 4)],
        ),
      ],
      wires: const [
        [GridPoint(0, 0), GridPoint(2, 0)],
        [GridPoint(0, 4), GridPoint(10, 4)],
        [GridPoint(4, 0), GridPoint(4, 2)],
      ],
    );

    final analysis = CircuitAnalysisResult.analyze(s);
    expect(analysis.mode, AnalysisMode.ac);
    expect(analysis.isValid, isTrue);
    expect(analysis.acSolution, isNotNull);
    expect(analysis.acExplanation, isNull);
    expect(analysis.explainError, isA<ExplainNotSupported>());

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(body: ExplanationPanel(analysis: analysis)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('توضیح گام‌به‌گام پشتیبانی نمی‌شود'), findsOneWidget);
  });

  testWidgets('DC circuit with C renders dcSteadyState step', (tester) async {
    final s = Schematic(
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(0, 0), GridPoint(0, 2)],
          value: 10,
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(0, 0), GridPoint(2, 0)],
          value: 1000,
        ),
        SchematicPart(
          id: 'C1',
          type: PartType.c,
          pins: const [GridPoint(2, 0), GridPoint(2, 2)],
          value: 1e-6,
        ),
        SchematicPart(
          id: 'G',
          type: PartType.gnd,
          pins: const [GridPoint(0, 2)],
        ),
      ],
      wires: const [
        [GridPoint(0, 2), GridPoint(2, 2)],
      ],
    );

    final analysis = CircuitAnalysisResult.analyze(s);
    expect(analysis.mode, AnalysisMode.dc);
    expect(analysis.isValid, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(body: ExplanationPanel(analysis: analysis)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('حالت ماندگار DC خازن و سلف'), findsOneWidget);
  });
}
