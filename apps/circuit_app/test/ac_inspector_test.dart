import 'package:circuit_app/state/schematic_editor.dart';
import 'package:circuit_app/theme/app_theme.dart';
import 'package:circuit_app/widgets/part_inspector_dialog.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('addPart with ac keeps value null and preserves acFrequency', () {
    final freq = AcFrequency(value: 50, unit: AcFrequencyUnit.hz);
    final acSrc = AcSource(amplitude: 10, phaseDeg: 45);
    final base = Schematic(
      acFrequency: freq,
      parts: const [],
      wires: const [],
    );

    final added = SchematicEditor.addPart(
      base,
      type: PartType.v,
      pins: const [GridPoint(0, 0), GridPoint(0, 2)],
      ac: acSrc,
    );

    expect(added.part.value, isNull);
    expect(added.part.ac, equals(acSrc));
    expect(added.part.isMissingValue, isFalse);
    expect(added.schematic.acFrequency, equals(freq));
    expect(added.schematic.version, 3);
  });

  testWidgets(
      'inspector disables value field for AC source and preserves ac on save',
      (tester) async {
    final acSrc = AcSource(amplitude: 12, phaseDeg: 30);
    final s = Schematic(
      acFrequency: AcFrequency(value: 60, unit: AcFrequencyUnit.hz),
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(0, 0), GridPoint(0, 2)],
          ac: acSrc,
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

    final tf = tester.widget<TextField>(
      find.byKey(const Key('inspector_value_field')),
    );
    expect(tf.enabled, isFalse);

    await tester.tap(find.text('اعمال تغییرات'));
    await tester.pumpAndSettle();

    expect(result, isA<UpdatePartAction>());
    final updated = (result as UpdatePartAction).part;
    expect(updated.value, isNull);
    expect(updated.ac, equals(acSrc));
  });
}
