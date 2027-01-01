import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/theme/app_theme.dart';
import 'package:circuit_app/widgets/explanation_panel.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Schematic _invertingSchematic({bool swapInputs = false}) {
  return Schematic(
    parts: [
      SchematicPart(
        id: 'V1',
        type: PartType.v,
        pins: const [GridPoint(0, 0), GridPoint(0, 4)],
        value: 1.0,
      ),
      SchematicPart(
        id: 'R1',
        type: PartType.r,
        pins: const [GridPoint(2, 0), GridPoint(4, 0)],
        value: 1000.0,
      ),
      SchematicPart(
        id: 'RF',
        type: PartType.r,
        pins: const [GridPoint(4, 0), GridPoint(8, 2)],
        value: 10000.0,
      ),
      SchematicPart(
        id: 'RL',
        type: PartType.r,
        pins: const [GridPoint(8, 2), GridPoint(8, 4)],
        value: 2000.0,
      ),
      SchematicPart(
        id: 'U1',
        type: PartType.opamp,
        pins: swapInputs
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
    ],
  );
}

void main() {
  const warningText =
      'هشدار: فیدبک مثبت تشخیص داده شد؛ این جواب ریاضی در مدار واقعی پایدار نیست.';

  testWidgets('op-amp analysis is valid and shows no warning for negative feedback',
      (tester) async {
    final analysis = CircuitAnalysisResult.analyze(_invertingSchematic());
    expect(analysis.isValid, isTrue);
    expect(analysis.warnings, isEmpty);
    expect(analysis.positiveFeedbackIds, isEmpty);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: ExplanationPanel(analysis: analysis),
        ),
      ),
    );

    expect(find.text('آپ‌امپ ایده‌آل'), findsOneWidget);
    expect(find.text(warningText), findsNothing);
    await tester.scrollUntilVisible(
      find.text('جریان و توان خروجی آپ‌امپ'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('جریان و توان خروجی آپ‌امپ'), findsOneWidget);
  });

  testWidgets('shows positive feedback warning line when inp and inn are swapped',
      (tester) async {
    final analysis = CircuitAnalysisResult.analyze(
      _invertingSchematic(swapInputs: true),
    );
    expect(analysis.isValid, isTrue);
    expect(analysis.positiveFeedbackIds, equals(const {'U1'}));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: ExplanationPanel(analysis: analysis),
        ),
      ),
    );

    expect(find.text('آپ‌امپ ایده‌آل'), findsOneWidget);
    expect(find.text(warningText), findsOneWidget);
  });
}
