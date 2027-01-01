import 'dart:convert';

import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/state/schematic_editor.dart';
import 'package:circuit_app/theme/app_theme.dart';
import 'package:circuit_app/utils/grid_geometry.dart';
import 'package:circuit_app/utils/numeric_input.dart';
import 'package:circuit_app/widgets/ac_frequency_dialog.dart';
import 'package:circuit_app/widgets/editor_toolbar.dart';
import 'package:circuit_app/widgets/schematic_canvas.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('SI presets for C and L carry exact SI values', () {
    final cPresets = siPresetsForPartType(PartType.c);
    expect(cPresets.map((p) => p.siValue).toList(), [1e-7, 1e-6, 1e-5, 1e-4]);
    final lPresets = siPresetsForPartType(PartType.l);
    expect(lPresets.map((p) => p.siValue).toList(), [1e-3, 1e-2, 1e-1, 1.0]);
  });

  test('placing AC sources initializes 50 Hz once and preserves custom frequency',
      () {
    var s = SchematicEditor.empty();
    final v1 = SchematicEditor.addPart(
      s,
      type: PartType.v,
      pins: const [GridPoint(0, 0), GridPoint(0, 2)],
      ac: AcSource(amplitude: 10, phaseDeg: 0),
    );
    s = v1.schematic;
    expect(s.acFrequency, equals(AcFrequency(value: 50, unit: AcFrequencyUnit.hz)));
    expect(s.version, 3);

    final custom = AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec);
    s = SchematicEditor.setAcFrequency(s, custom);
    final i1 = SchematicEditor.addPart(
      s,
      type: PartType.i,
      pins: const [GridPoint(2, 0), GridPoint(2, 2)],
      ac: AcSource(amplitude: 1, phaseDeg: 0),
    );
    expect(i1.schematic.acFrequency, equals(custom));

    final rt = Schematic.fromJson(jsonDecode(jsonEncode(i1.schematic.toJson())));
    expect(rt, equals(i1.schematic));
    expect(rt.version, 3);
  });

  test('end-to-end RC AC circuit built via editor ops solves to 5 - 5j', () {
    var s = SchematicEditor.empty();
    s = SchematicEditor.addPart(
      s,
      type: PartType.v,
      pins: const [GridPoint(0, 0), GridPoint(0, 2)],
      ac: AcSource(amplitude: 10, phaseDeg: 0),
    ).schematic;
    s = SchematicEditor.addPart(
      s,
      type: PartType.r,
      pins: const [GridPoint(0, 0), GridPoint(2, 0)],
      value: 1000,
    ).schematic;
    s = SchematicEditor.addPart(
      s,
      type: PartType.c,
      pins: const [GridPoint(2, 0), GridPoint(2, 2)],
      value: 1e-6,
    ).schematic;
    s = SchematicEditor.addPart(
      s,
      type: PartType.gnd,
      pins: const [GridPoint(0, 2)],
    ).schematic;
    s = SchematicEditor.addWire(s, const [GridPoint(0, 2), GridPoint(2, 2)]);
    s = SchematicEditor.setAcFrequency(
      s,
      AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec),
    );

    final analysis = CircuitAnalysisResult.analyze(s);
    expect(analysis.mode, AnalysisMode.ac);
    expect(analysis.isValid, isTrue);
    expect(analysis.acExplanation, isNotNull);
    final v2 = analysis.acSolution!.nodeVoltages['2']!;
    expect(v2.re, closeTo(5.0, 1e-9));
    expect(v2.im, closeTo(-5.0, 1e-9));
  });

  testWidgets('AC frequency dialog supports kHz, presets, rejects <= 0',
      (tester) async {
    ({bool cancelled, AcFrequency? frequency})? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showAcFrequencyDialog(
                  context,
                  current: AcFrequency(value: 50, unit: AcFrequencyUnit.hz),
                  hasAcSources: true,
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

    // Reject 0.
    await tester.enterText(find.byKey(const Key('ac_frequency_field')), '0');
    await tester.tap(find.byKey(const Key('ac_frequency_save')));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.textContaining('بزرگ‌تر از صفر'), findsOneWidget);

    // Preset 1 kHz saves as 1000 Hz.
    await tester.tap(find.text('1 kHz'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ac_frequency_save')));
    await tester.pumpAndSettle();

    expect(result?.cancelled, isFalse);
    expect(
      result?.frequency,
      equals(AcFrequency(value: 1000, unit: AcFrequencyUnit.hz)),
    );
  });

  testWidgets('palette includes C, L, AC voltage, and AC current items',
      (tester) async {
    final tools = [
      for (final cat in kToolPaletteCategories)
        for (final item in cat.items) item.tool,
    ];
    expect(tools, contains(EditorTool.capacitor));
    expect(tools, contains(EditorTool.inductor));
    expect(tools, contains(EditorTool.acVoltage));
    expect(tools, contains(EditorTool.acCurrent));
  });

  testWidgets('paints C, L, AC V, and AC I in both H and V without errors',
      (tester) async {
    final s = Schematic(
      acFrequency: AcFrequency(value: 50, unit: AcFrequencyUnit.hz),
      parts: [
        SchematicPart(
          id: 'C1',
          type: PartType.c,
          pins: const [GridPoint(0, 0), GridPoint(2, 0)],
          value: 1e-6,
        ),
        SchematicPart(
          id: 'C2',
          type: PartType.c,
          pins: const [GridPoint(0, 2), GridPoint(0, 4)],
          value: 1e-6,
        ),
        SchematicPart(
          id: 'L1',
          type: PartType.l,
          pins: const [GridPoint(3, 0), GridPoint(5, 0)],
          value: 1e-3,
        ),
        SchematicPart(
          id: 'L2',
          type: PartType.l,
          pins: const [GridPoint(3, 2), GridPoint(3, 4)],
          value: 1e-3,
        ),
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(6, 0), GridPoint(8, 0)],
          ac: AcSource(amplitude: 10, phaseDeg: 0),
        ),
        SchematicPart(
          id: 'V2',
          type: PartType.v,
          pins: const [GridPoint(6, 2), GridPoint(6, 4)],
          ac: AcSource(amplitude: 10, phaseDeg: 0),
        ),
        SchematicPart(
          id: 'I1',
          type: PartType.i,
          pins: const [GridPoint(9, 0), GridPoint(11, 0)],
          ac: AcSource(amplitude: 1, phaseDeg: 90),
        ),
        SchematicPart(
          id: 'I2',
          type: PartType.i,
          pins: const [GridPoint(9, 2), GridPoint(9, 4)],
          ac: AcSource(amplitude: 1, phaseDeg: -45),
        ),
      ],
      wires: const [],
    );

    const _ = GridGeometry.unbounded();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 600,
            child: SchematicCanvas(schematic: s),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('frequency dialog has no overflow at 360x740 (1.3x) and 1280x800',
      (tester) async {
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
            child: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showAcFrequencyDialog(
                    context,
                    current: AcFrequency(value: 50, unit: AcFrequencyUnit.hz),
                    hasAcSources: false,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('انصراف'));
      await tester.pumpAndSettle();
    }
  });
}
