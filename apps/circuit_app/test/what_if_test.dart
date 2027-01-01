import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/main.dart';
import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/state/what_if.dart';
import 'package:circuit_app/widgets/error_banner.dart';
import 'package:circuit_app/widgets/schematic_canvas.dart';
import 'package:circuit_app/widgets/what_if_sheet.dart';
import 'package:circuit_core/circuit_core.dart' as core;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/workspace_actions.dart';

void main() {
  group('What-If pure calculation and validation', () {
    test(
      'ValueDelta computes delta, percent, and respects 1e-9 zero epsilon',
      () {
        final normal = ValueDelta.compare(8.0, 6.0);
        expect(normal.changed, isTrue);
        expect(normal.delta, closeTo(-2.0, 1e-12));
        expect(normal.percentChange, closeTo(-25.0, 1e-12));
        expect(normal.directionFlipped, isFalse);

        // Near-zero delta (< 1e-9) is treated as unchanged.
        final tinyDiff = ValueDelta.compare(5.0, 5.0 + 5e-10);
        expect(tinyDiff.changed, isFalse);
        expect(tinyDiff.delta, equals(0.0));
        expect(tinyDiff.percentChange, isNull);
        expect(tinyDiff.directionFlipped, isFalse);

        // Near-zero baseline (< 1e-9) is treated as zero: no percent change.
        final zeroBase = ValueDelta.compare(0.0, 3.0);
        expect(zeroBase.changed, isTrue);
        expect(zeroBase.delta, closeTo(3.0, 1e-12));
        expect(zeroBase.percentChange, isNull);
        expect(zeroBase.directionFlipped, isFalse);

        final nearZeroBase = ValueDelta.compare(5e-10, -2.0);
        expect(nearZeroBase.before, equals(0.0));
        expect(nearZeroBase.changed, isTrue);
        expect(nearZeroBase.percentChange, isNull);
        expect(nearZeroBase.directionFlipped, isFalse);

        // Near-zero crossing is NOT a sign flip.
        final nearZeroCross = ValueDelta.compare(-1e-10, 1e-10);
        expect(nearZeroCross.changed, isFalse);
        expect(nearZeroCross.directionFlipped, isFalse);

        // Genuine sign flip between non-zero values.
        final flip = ValueDelta.compare(2.0, -1.0);
        expect(flip.changed, isTrue);
        expect(flip.directionFlipped, isTrue);
        expect(flip.delta, closeTo(-3.0, 1e-12));
        expect(flip.percentChange, closeTo(-150.0, 1e-12));

        // Negative baseline percent matches delta sign.
        final negBase = ValueDelta.compare(-10.0, -5.0);
        expect(negBase.changed, isTrue);
        expect(negBase.delta, closeTo(5.0, 1e-12));
        expect(negBase.percentChange, closeTo(50.0, 1e-12));
        expect(negBase.directionFlipped, isFalse);

        // Nullable metrics (e.g., Thevenin vth/isc/rth).
        final bothNull = ValueDelta.compare(null, null);
        expect(bothNull.changed, isFalse);
        final becameDefined = ValueDelta.compare(null, 5.0);
        expect(becameDefined.changed, isTrue);
        expect(becameDefined.delta, isNull);
        expect(becameDefined.percentChange, isNull);
      },
    );

    test(
      'logarithmic slider scales 0.1x..10x preserving sign and hides for 0',
      () {
        expect(canUseWhatIfSlider(1000), isTrue);
        expect(canUseWhatIfSlider(-10), isTrue);
        expect(canUseWhatIfSlider(0), isFalse);
        expect(canUseWhatIfSlider(5e-10), isFalse);

        expect(valueFromWhatIfSlider(1000, -1.0), closeTo(100.0, 1e-9));
        expect(valueFromWhatIfSlider(1000, 0.0), closeTo(1000.0, 1e-9));
        expect(valueFromWhatIfSlider(1000, 1.0), closeTo(10000.0, 1e-9));

        // Negative baseline keeps negative sign.
        expect(valueFromWhatIfSlider(-10, -1.0), closeTo(-1.0, 1e-9));
        expect(valueFromWhatIfSlider(-10, 0.0), closeTo(-10.0, 1e-9));
        expect(valueFromWhatIfSlider(-10, 1.0), closeTo(-100.0, 1e-9));

        expect(whatIfSliderFromValue(-10, -100), closeTo(1.0, 1e-9));
        expect(whatIfSliderFromValue(-10, -1), closeTo(-1.0, 1e-9));
        expect(whatIfSliderFromValue(-10, 5), equals(kWhatIfMinLogScale));
      },
    );

    test(
      'validateWhatIfInput rejects R <= 0, non-finite, and empty inputs',
      () {
        expect(validateWhatIfInput(core.PartType.r, '0').error, isNotNull);
        expect(validateWhatIfInput(core.PartType.r, '-100').error, isNotNull);
        expect(validateWhatIfInput(core.PartType.r, 'NaN').error, isNotNull);
        expect(
          validateWhatIfInput(core.PartType.r, 'Infinity').error,
          isNotNull,
        );
        expect(validateWhatIfInput(core.PartType.r, '').error, isNotNull);
        expect(validateWhatIfInput(core.PartType.r, 'abc').error, isNotNull);
        expect(
          validateWhatIfInput(core.PartType.r, '2500').value,
          equals(2500),
        );

        // Voltage, current, and dependent source gains allow 0 and negatives.
        expect(validateWhatIfInput(core.PartType.v, '0').error, isNull);
        expect(validateWhatIfInput(core.PartType.v, '-12').value, equals(-12));
        expect(validateWhatIfInput(core.PartType.i, '0').error, isNull);
        expect(validateWhatIfInput(core.PartType.vcvs, '-3').value, equals(-3));
      },
    );

    test('whatIfValueLabel labels dependent sources as gain (بهره)', () {
      expect(whatIfValueLabel(core.PartType.vcvs), 'بهره');
      expect(whatIfValueLabel(core.PartType.vccs), 'بهره');
      expect(whatIfValueLabel(core.PartType.ccvs), 'بهره');
      expect(whatIfValueLabel(core.PartType.cccs), 'بهره');
      expect(whatIfValueLabel(core.PartType.r), 'مقاومت');
      expect(whatIfValueLabel(core.PartType.v), 'ولتاژ');
      expect(whatIfValueLabel(core.PartType.i), 'جریان');
    });

    test('WhatIfComparison reflects live voltage divider and query deltas', () {
      final preset = sampleCircuits
          .firstWhere((p) => p.id == 'thevenin_divider')
          .schematic;
      final baseAnalysis = CircuitAnalysisResult.analyze(preset);
      final modSchematic = applyWhatIfOverrides(preset, {'R1': 3000});
      final modAnalysis = CircuitAnalysisResult.analyze(modSchematic);

      expect(hasWhatIfChanges(preset, {'R1': 2000 + 5e-10}), isFalse);
      expect(hasWhatIfChanges(preset, {'R1': 3000}), isTrue);

      final cmp = WhatIfComparison.fromResults(
        baseline: baseAnalysis,
        modified: modAnalysis,
      );
      expect(cmp.nodeVoltages.any((n) => n.voltage.changed), isTrue);
      expect(cmp.branches.any((b) => b.changed), isTrue);
      expect(cmp.queries.length, equals(preset.queries.length));
      expect(cmp.queries.any((q) => q.changed), isTrue);
    });

    test(
      'unsolvable modified dependent-source gain surfaces analysis error',
      () {
        // VCVS drives node 2 directly from V1 - V2 => singular when gain = 1.
        final schematic = core.Schematic(
          version: 2,
          parts: [
            core.SchematicPart(
              id: 'V1',
              type: core.PartType.v,
              pins: const [core.GridPoint(0, 0), core.GridPoint(0, 4)],
              value: 10,
            ),
            core.SchematicPart(
              id: 'R1',
              type: core.PartType.r,
              pins: const [core.GridPoint(0, 0), core.GridPoint(4, 0)],
              value: 1000,
            ),
            core.SchematicPart(
              id: 'E1',
              type: core.PartType.vcvs,
              pins: const [core.GridPoint(4, 0), core.GridPoint(4, 4)],
              value: 2,
              control: core.SchematicControl.voltage([
                core.PinRef(part: 'R1', pin: 'a'),
                core.PinRef(part: 'R1', pin: 'b'),
              ]),
            ),
            core.SchematicPart(
              id: 'G1',
              type: core.PartType.gnd,
              pins: const [core.GridPoint(0, 4)],
            ),
          ],
          wires: const [
            [core.GridPoint(0, 4), core.GridPoint(4, 4)],
          ],
        );

        final baseAnalysis = CircuitAnalysisResult.analyze(schematic);
        expect(baseAnalysis.isValid, isTrue);

        // E1 = -1 * (V1 - V2) => V2 = -V1 + V2 => V1 = 0, contradicts V1 = 10.
        final singular = applyWhatIfOverrides(schematic, {'E1': -1.0});
        final modAnalysis = CircuitAnalysisResult.analyze(singular);
        expect(modAnalysis.isValid, isFalse);
        expect(modAnalysis.errorTitle, isNotEmpty);
      },
    );
  });

  group('What-If UI widget tests', () {
    testWidgets(
      'opens sheet, updates delta live, guards invalid R, cancels cleanly, and applies in one undo step',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const CircuitApp());
        await tester.pumpAndSettle();

        SchematicCanvas currentCanvas() =>
            tester.widget<SchematicCanvas>(find.byType(SchematicCanvas));

        final origR1 = currentCanvas().schematic.parts.firstWhere(
          (p) => p.id == 'R1',
        );
        expect(origR1.value, equals(2000));

        // Open What-If dialog from AskPanel.
        await tester.tap(find.text('پرسش و What-If'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('مقایسه (قبل و بعد)'));
        await tester.pumpAndSettle();

        final applyFinder = find.widgetWithText(
          FilledButton,
          'اعمال تغییرات به مدار',
        );
        // Apply is disabled when nothing changed.
        expect(tester.widget<FilledButton>(applyFinder).onPressed, isNull);

        // Select R1 and double it to 4000 Ω.
        await tester.tap(find.widgetWithText(ChoiceChip, 'R1'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('what_if_input_R1')),
          '4000',
        );
        await tester.pumpAndSettle();

        // Live comparison shows N2 changed from 8 V to 6 V (-2 V, -25.0%).
        expect(find.text('6 V'), findsWidgets);
        expect(find.text('−2 V'), findsWidgets);
        expect(find.text('−25.0%'), findsWidgets);
        expect(tester.widget<FilledButton>(applyFinder).onPressed, isNotNull);

        // Enter invalid R = 0 -> inline error, keeps last valid result (6 V), disables Apply.
        await tester.enterText(
          find.byKey(const ValueKey('what_if_input_R1')),
          '0',
        );
        await tester.pumpAndSettle();
        expect(
          find.text('مقدار مقاومت باید بزرگ‌تر از صفر باشد.'),
          findsOneWidget,
        );
        expect(find.text('6 V'), findsWidgets);
        expect(tester.widget<FilledButton>(applyFinder).onPressed, isNull);

        // Cancel without applying -> main schematic is untouched.
        await tester.tap(find.text('بستن'));
        await tester.pumpAndSettle();
        expect(
          currentCanvas().schematic.parts.firstWhere((p) => p.id == 'R1').value,
          equals(2000),
        );

        // Re-open, change BOTH R1 (4000) and R2 (2000), and apply in ONE undo step.
        await tester.tap(find.text('مقایسه (قبل و بعد)'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'R1'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('what_if_input_R1')),
          '4000',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'R2'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('what_if_input_R2')),
          '2000',
        );
        await tester.pumpAndSettle();

        await tester.tap(applyFinder);
        await tester.pumpAndSettle();

        expect(
          currentCanvas().schematic.parts.firstWhere((p) => p.id == 'R1').value,
          equals(4000),
        );
        expect(
          currentCanvas().schematic.parts.firstWhere((p) => p.id == 'R2').value,
          equals(2000),
        );

        // Tap Undo ONCE -> both revert to baseline.
        await tester.tap(find.byTooltip('واگرد (Undo)'));
        await tester.pumpAndSettle();

        expect(
          currentCanvas().schematic.parts.firstWhere((p) => p.id == 'R1').value,
          equals(2000),
        );
        expect(
          currentCanvas().schematic.parts.firstWhere((p) => p.id == 'R2').value,
          equals(4000),
        );
      },
    );

    testWidgets(
      'hides slider for zero baseline and preserves sign for negative',
      (WidgetTester tester) async {
        final schematic = core.Schematic(
          version: 2,
          parts: [
            core.SchematicPart(
              id: 'V_ZERO',
              type: core.PartType.v,
              pins: const [core.GridPoint(0, 0), core.GridPoint(0, 4)],
              value: 0,
            ),
            core.SchematicPart(
              id: 'V_NEG',
              type: core.PartType.v,
              pins: const [core.GridPoint(4, 0), core.GridPoint(4, 4)],
              value: -10,
            ),
            core.SchematicPart(
              id: 'R1',
              type: core.PartType.r,
              pins: const [core.GridPoint(0, 0), core.GridPoint(4, 0)],
              value: 1000,
            ),
            core.SchematicPart(
              id: 'G1',
              type: core.PartType.gnd,
              pins: const [core.GridPoint(0, 4)],
            ),
          ],
          wires: const [
            [core.GridPoint(0, 4), core.GridPoint(4, 4)],
          ],
        );
        final analysis = CircuitAnalysisResult.analyze(schematic);
        expect(analysis.isValid, isTrue);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showWhatIfComparison(
                    context,
                    baselineSchematic: schematic,
                    baselineAnalysis: analysis,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        // V_ZERO is selected first -> slider is hidden.
        expect(
          find.byKey(const ValueKey('what_if_slider_V_ZERO')),
          findsNothing,
        );
        expect(
          find.text(
            'مقدار پایه صفر است؛ مقدار جدید را فقط به‌صورت عددی وارد کنید.',
          ),
          findsOneWidget,
        );

        // Select V_NEG (-10 V) -> slider is visible and scales negatively.
        await tester.tap(find.widgetWithText(ChoiceChip, 'V_NEG'));
        await tester.pumpAndSettle();
        final sliderFinder = find.byKey(const ValueKey('what_if_slider_V_NEG'));
        expect(sliderFinder, findsOneWidget);
        final slider = tester.widget<Slider>(sliderFinder);
        slider.onChanged!(1.0);
        await tester.pumpAndSettle();
        final field = tester.widget<TextField>(
          find.byKey(const ValueKey('what_if_input_V_NEG')),
        );
        expect(field.controller!.text, equals('-100'));
      },
    );

    testWidgets('labels dependent source value as بهره (gain) with unit', (
      WidgetTester tester,
    ) async {
      final preset = sampleCircuits
          .firstWhere((p) => p.id == 'dependent_vcvs')
          .schematic;
      final analysis = CircuitAnalysisResult.analyze(preset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showWhatIfComparison(
                  context,
                  baselineSchematic: preset,
                  baselineAnalysis: analysis,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'E1'));
      await tester.pumpAndSettle();

      expect(find.text('بهره (V/V)'), findsOneWidget);
    });

    testWidgets('disables What-If entry with reason when baseline is invalid', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const CircuitApp());
      await tester.pumpAndSettle();

      const invalidJson = '''
      {
        "version": 2,
        "parts": [
          {"id": "V1", "type": "V", "pins": [[0, 0], [0, 4]], "value": 10},
          {"id": "R1", "type": "R", "pins": [[0, 0], [4, 0]], "value": null},
          {"id": "G1", "type": "GND", "pins": [[0, 4]]}
        ],
        "wires": []
      }
      ''';

      await openJsonFromDrawer(tester);
      await tester.enterText(find.byType(TextField), invalidJson);
      await tester.tap(find.text('بارگذاری JSON'));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorBanner), findsWidgets);
      await tester.tap(find.text('پرسش و What-If'));
      await tester.pumpAndSettle();
      final whatIfButton = find.widgetWithText(
        FilledButton,
        'مقایسه (قبل و بعد)',
      );
      expect(tester.widget<FilledButton>(whatIfButton).onPressed, isNull);
      expect(find.textContaining('غیرفعال:'), findsOneWidget);
    });
  });
}
