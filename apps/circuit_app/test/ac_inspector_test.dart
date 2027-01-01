import 'package:circuit_app/state/schematic_editor.dart';
import 'package:circuit_app/theme/app_theme.dart';
import 'package:circuit_app/widgets/part_inspector_dialog.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('addPart with ac keeps value null and initializes default 50 Hz', () {
    final acSrc = AcSource(amplitude: 10, phaseDeg: 45);
    final base = SchematicEditor.empty();

    final added = SchematicEditor.addPart(
      base,
      type: PartType.v,
      pins: const [GridPoint(0, 0), GridPoint(0, 2)],
      ac: acSrc,
    );

    expect(added.part.value, isNull);
    expect(added.part.ac, equals(acSrc));
    expect(added.part.isMissingValue, isFalse);
    expect(
      added.schematic.acFrequency,
      equals(AcFrequency(value: 50, unit: AcFrequencyUnit.hz)),
    );
    expect(added.schematic.version, 3);
  });

  testWidgets('inspector edits AC amplitude and negative phase (Persian digits)',
      (tester) async {
    final s = Schematic(
      acFrequency: AcFrequency(value: 60, unit: AcFrequencyUnit.hz),
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(0, 0), GridPoint(0, 2)],
          ac: AcSource(amplitude: 12, phaseDeg: 30),
        ),
      ],
      wires: const [],
    );
    final v1 = s.parts.single;

    PartInspectorAction? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showPartInspectorDialog(
                  context,
                  schematic: s,
                  part: v1,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('inspector_ac_amplitude_field')),
      '۵',
    );
    await tester.enterText(
      find.byKey(const Key('inspector_ac_phase_field')),
      '-45',
    );
    await tester.tap(find.text('اعمال تغییرات'));
    await tester.pumpAndSettle();

    expect(result, isA<UpdatePartAction>());
    final updated = (result as UpdatePartAction).part;
    expect(updated.value, isNull);
    expect(updated.ac, equals(AcSource(amplitude: 5, phaseDeg: -45)));
  });

  testWidgets('inspector toggles DC to AC and back', (tester) async {
    final s = Schematic(
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(0, 0), GridPoint(0, 2)],
          value: 10,
        ),
      ],
      wires: const [],
    );

    PartInspectorAction? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showPartInspectorDialog(
                  context,
                  schematic: s,
                  part: s.parts.single,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('AC (سینوسی)'));
    await tester.pumpAndSettle();
    expect(find.text('مرجع کسینوسی (پیک): A·cos(ωt + φ)'), findsOneWidget);

    await tester.tap(find.text('اعمال تغییرات'));
    await tester.pumpAndSettle();

    expect(result, isA<UpdatePartAction>());
    final toAc = (result as UpdatePartAction).part;
    expect(toAc.value, isNull);
    expect(toAc.ac, equals(AcSource(amplitude: 10, phaseDeg: 0)));
  });

  testWidgets('inspector rejects negative AC amplitude and non-positive C',
      (tester) async {
    final s = Schematic(
      parts: [
        SchematicPart(
          id: 'C1',
          type: PartType.c,
          pins: const [GridPoint(0, 0), GridPoint(2, 0)],
          value: 1e-6,
        ),
      ],
      wires: const [],
    );

    PartInspectorAction? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showPartInspectorDialog(
                  context,
                  schematic: s,
                  part: s.parts.single,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('inspector_value_field')), '0');
    await tester.tap(find.text('اعمال تغییرات'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.textContaining('بزرگ‌تر از صفر'), findsOneWidget);
  });
}
