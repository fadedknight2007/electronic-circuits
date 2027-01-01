import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/main.dart';
import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/state/circuit_library_store.dart';
import 'package:circuit_app/theme/app_theme.dart';
import 'package:circuit_app/theme/app_tokens.dart';
import 'package:circuit_app/utils/grid_geometry.dart';
import 'package:circuit_app/utils/multimeter.dart';
import 'package:circuit_app/utils/wire_currents.dart';
import 'package:circuit_app/widgets/ask_panel.dart';
import 'package:circuit_app/widgets/auxiliary_explain_sheet.dart';
import 'package:circuit_app/widgets/circuit_library_sheet.dart';
import 'package:circuit_app/widgets/error_banner.dart';
import 'package:circuit_app/widgets/explanation_panel.dart';
import 'package:circuit_app/widgets/json_io_dialog.dart';
import 'package:circuit_app/widgets/multimeter_card.dart';
import 'package:circuit_app/widgets/query_manager_sheet.dart';
import 'package:circuit_app/widgets/results_panel.dart';
import 'package:circuit_app/widgets/schematic_canvas.dart';
import 'package:circuit_app/widgets/schematic_painter.dart';
import 'package:circuit_app/widgets/what_if_sheet.dart';
import 'package:circuit_core/circuit_core.dart' as core;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget wrapApp(
    Widget child, {
    Brightness brightness = Brightness.light,
    double textScale = 1.0,
  }) {
    return MaterialApp(
      theme: buildAppTheme(brightness),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: TextDirection.rtl, child: child),
      ),
    );
  }

  testWidgets(
    '1. Three tabs render at 360x740 and 1280x800 and preserve scroll',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Narrow
      tester.view.physicalSize = const Size(360, 740);
      await tester.pumpWidget(const CircuitApp());
      await tester.pumpAndSettle();
      expect(find.text('نتایج'), findsOneWidget);
      expect(find.text('گام‌به‌گام'), findsOneWidget);
      expect(find.text('پرسش و What-If'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Wide
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpWidget(const CircuitApp());
      await tester.pumpAndSettle();
      expect(find.text('نتایج'), findsOneWidget);
      expect(find.text('گام‌به‌گام'), findsOneWidget);
      expect(find.text('پرسش و What-If'), findsOneWidget);

      final listScroll = find.descendant(
        of: find.byType(ResultsPanel),
        matching: find.byType(Scrollable),
      );
      await tester.drag(listScroll.first, const Offset(0, -180));
      await tester.pumpAndSettle();
      final beforeOffset = tester
          .state<ScrollableState>(listScroll.first)
          .position
          .pixels;
      expect(beforeOffset, greaterThan(0));

      await tester.tap(find.text('گام‌به‌گام'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نتایج'));
      await tester.pumpAndSettle();

      final afterOffset = tester
          .state<ScrollableState>(listScroll.first)
          .position
          .pixels;
      expect(afterOffset, equals(beforeOffset));
    },
  );

  testWidgets(
    '2. 1280x800 400px panel keeps status chips inside panel without h-scroll',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const CircuitApp());
      await tester.pumpAndSettle();

      final panelFinder = find.byType(ResultsPanel);
      final panelRect = tester.getRect(panelFinder);

      final hScrolls = find.descendant(
        of: panelFinder,
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
        ),
      );
      expect(hScrolls, findsNothing);

      for (final label in ['مصرف‌کننده', 'تولیدکننده']) {
        final found = find.descendant(
          of: panelFinder,
          matching: find.text(label),
        );
        expect(found, findsWidgets);
        for (final el in found.evaluate()) {
          final box = el.renderObject! as RenderBox;
          final topLeft = box.localToGlobal(Offset.zero);
          final rect = topLeft & box.size;
          expect(rect.left, greaterThanOrEqualTo(panelRect.left - 0.5));
          expect(rect.right, lessThanOrEqualTo(panelRect.right + 0.5));
        }
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('3. LayoutBuilder switches cards (<640) and table (>=640)', (
    tester,
  ) async {
    final schematic = sampleCircuits[0].schematic;
    final analysis = CircuitAnalysisResult.analyze(schematic);

    await tester.pumpWidget(
      wrapApp(
        Scaffold(
          body: SizedBox(
            width: 500,
            height: 700,
            child: ResultsPanel(analysis: analysis, schematic: schematic),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Table), findsNothing);
    expect(find.text('مصرف‌کننده'), findsWidgets);

    await tester.pumpWidget(
      wrapApp(
        Scaffold(
          body: SizedBox(
            width: 680,
            height: 700,
            child: ResultsPanel(analysis: analysis, schematic: schematic),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Table), findsOneWidget);
  });

  testWidgets(
    '4. Explanation stepping updates counter, buttons, highlight without refit',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const CircuitApp());
      await tester.pumpAndSettle();

      final canvasBefore = tester.widget<SchematicCanvas>(
        find.byType(SchematicCanvas),
      );
      final initialFitKey = canvasBefore.fitKey;

      await tester.tap(find.text('گام‌به‌گام'));
      await tester.pumpAndSettle();

      final prevBtn = find.byKey(const Key('step_prev_button'));
      final nextBtn = find.byKey(const Key('step_next_button'));
      expect(tester.widget<TextButton>(prevBtn).onPressed, isNull);
      expect(tester.widget<TextButton>(nextBtn).onPressed, isNotNull);

      await tester.tap(nextBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('1 / '), findsOneWidget);
      expect(tester.widget<TextButton>(prevBtn).onPressed, isNull);

      await tester.tap(nextBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('2 / '), findsOneWidget);
      expect(tester.widget<TextButton>(prevBtn).onPressed, isNotNull);

      final canvasAfter = tester.widget<SchematicCanvas>(
        find.byType(SchematicCanvas),
      );
      expect(canvasAfter.fitKey, equals(initialFitKey));
    },
  );

  testWidgets('5. What-If accepts Persian digits and pins key-change strip', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final schematic = sampleCircuits[0].schematic;
    final analysis = CircuitAnalysisResult.analyze(schematic);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 740),
            viewInsets: EdgeInsets.only(bottom: 240),
          ),
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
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
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'R1'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('what_if_input_R1')),
      '۱۰۰۰',
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('what_if_key_changes_strip')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    '6. multimeter.dart pin mapping, series detection & duplicate check',
    () {
      final schematic = sampleCircuits[0].schematic;
      final analysis = CircuitAnalysisResult.analyze(schematic);
      final conv = analysis.conversion!;
      final sol = analysis.solution!;

      // Exact pin maps to that pin.
      final r1Pin = mapPointToPinRef(
        schematic,
        conv,
        const core.GridPoint(3, 1),
      );
      expect(r1Pin, equals(core.PinRef(part: 'R1', pin: 'a')));

      // Ground wire maps to GND pin.
      final gndWirePin = mapWireToPinRef(
        schematic,
        conv,
        const core.GridPoint(7, 5),
        const core.GridPoint(1, 5),
      );
      expect(gndWirePin, equals(core.PinRef(part: 'G1', pin: 'g')));

      // Pinless unconnected point returns null.
      final none = mapPointToPinRef(
        schematic,
        conv,
        const core.GridPoint(99, 99),
      );
      expect(none, isNull);

      // Series detection on voltage divider excludes GND pins.
      final wc = WireCurrents.compute(
        schematic: schematic,
        conversion: conv,
        solution: sol,
      );
      final seriesR1 = wc.seriesElementAtPointOnSegment(
        const core.GridPoint(5, 1),
        const core.GridPoint(7, 1),
        6.0,
        1.0,
      );
      expect(seriesR1, isNotNull);
      expect(seriesR1!.elementId, anyOf('R1', 'R2'));

      // Duplicate detection ignores exclude order.
      final q1 = core.SchematicTheveninQuery(
        [core.PinRef(part: 'R1', pin: 'a'), core.PinRef(part: 'G1', pin: 'g')],
        exclude: const ['R1', 'R2'],
      );
      final q2 = core.SchematicTheveninQuery(
        [core.PinRef(part: 'R1', pin: 'a'), core.PinRef(part: 'G1', pin: 'g')],
        exclude: const ['R2', 'R1'],
      );
      expect(isDuplicateQuery([q1], q2), isTrue);
      expect(
        validateQueryBeforeSave(
          schematic: schematic,
          baseline: analysis,
          query: q1,
        ),
        isNull,
      );
    },
  );

  testWidgets(
    '7-8. Multimeter activates from dock, hides probe, keeps dock, restores on exit',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const CircuitApp());
      await tester.pumpAndSettle();

      // Open multimeter from dock button (canvas floating button was removed in Phase 4).
      expect(find.byKey(const Key('canvas_multimeter_button')), findsNothing);
      final mmBtn = find.byKey(const Key('tool_meter'));
      expect(mmBtn, findsOneWidget);
      await tester.tap(mmBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('multimeter_card')), findsOneWidget);
      expect(find.byKey(const Key('smart_probe_card')), findsNothing);
      // Dock stays visible while multimeter is active.
      expect(find.byKey(const Key('tool_resistor')), findsOneWidget);

      final canvasDuring = tester.widget<SchematicCanvas>(
        find.byType(SchematicCanvas),
      );
      expect(canvasDuring.multimeterActive, isTrue);
      expect(canvasDuring.enableProbe, isFalse);

      // Exit restores smart probe.
      await tester.tap(find.byKey(const Key('multimeter_close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('multimeter_card')), findsNothing);
      expect(find.byKey(const Key('tool_resistor')), findsOneWidget);
      final canvasAfter = tester.widget<SchematicCanvas>(
        find.byType(SchematicCanvas),
      );
      expect(canvasAfter.multimeterActive, isFalse);
      expect(canvasAfter.enableProbe, isTrue);
    },
  );

  testWidgets(
    '9. Both themes paint probes & neutral tonal buttons avoid accent',
    (tester) async {
      final schematic = sampleCircuits[0].schematic;
      final geom = GridGeometry.forSchematic(schematic);

      for (final brightness in [Brightness.light, Brightness.dark]) {
        final tokens = brightness == Brightness.dark
            ? AppTokens.dark
            : AppTokens.light;
        await tester.pumpWidget(
          wrapApp(
            Scaffold(
              body: CustomPaint(
                size: geom.canvasSize,
                painter: SchematicPainter(
                  schematic: schematic,
                  geometry: geom,
                  colorScheme: ThemeData(brightness: brightness).colorScheme,
                  redProbePoint: const core.GridPoint(3, 1),
                  blackProbePoint: const core.GridPoint(4, 5),
                  probeRedColor: tokens.probeRed,
                  probeBlackColor: tokens.probeBlack,
                  probeHaloColor: tokens.probeHalo,
                ),
              ),
            ),
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      // Verify neutral tonal button in AskPanel does not use accent.
      final analysis = CircuitAnalysisResult.analyze(schematic);
      await tester.pumpWidget(
        wrapApp(
          Scaffold(
            body: SizedBox(
              width: 360,
              height: 700,
              child: AskPanel(
                analysis: analysis,
                onManageQueries: () {},
                onOpenMultimeter: () {},
                onOpenWhatIf: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final manageBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'مدیریت پرسش‌ها'),
      );
      final bg = manageBtn.style?.backgroundColor?.resolve({});
      expect(bg, isNot(equals(AppTokens.light.accent)));
      expect(bg, equals(AppTokens.light.surfaceAlt));
    },
  );

  testWidgets(
    '10. Sheets render at 360x740 with textScale 1.3 without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final schematic = sampleCircuits[0].schematic;
      final store = InMemoryCircuitLibraryStore();

      // MultimeterCard
      await tester.pumpWidget(
        wrapApp(
          Scaffold(
            body: SingleChildScrollView(
              child: MultimeterCard(
                mode: MultimeterMode.voltage,
                onModeChanged: (_) {},
                activeProbeSlot: ActiveProbeSlot.red,
                onActiveProbeSlotChanged: (_) {},
                redPin: core.PinRef(part: 'R1', pin: 'a'),
                blackPin: null,
                effectiveBlackPin: core.PinRef(part: 'G1', pin: 'g'),
                voltageReading: 12.0,
                tappedPart: null,
                tappedPartCurrent: null,
                tappedPartPower: null,
                tappedWireCurrent: null,
                tappedSeriesElement: null,
                isWireTap: false,
                theveninResult: null,
                theveninError: null,
                elementOptions: const ['V1', 'R1', 'R2'],
                excludedIds: const {},
                onToggleExclude: (_) {},
                statusMessage: null,
                canSavePrimary: true,
                onClearProbes: () {},
                onSavePrimary: () {},
                onSaveNorton: () {},
                onClose: () {},
              ),
            ),
          ),
          textScale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Library sheet
      await tester.pumpWidget(
        wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showCircuitLibrarySheet(
                    context,
                    store: store,
                    currentSchematic: schematic,
                    activeCircuitId: null,
                    activeCircuitName: null,
                    hasUnsavedChanges: false,
                    onSaved: (_) {},
                    onRenamed: (_) {},
                    onDeleted: (_) {},
                    samples: sampleCircuits,
                    onSampleSelected: (_) {},
                  ),
                  child: const Text('lib'),
                ),
              ),
            ),
          ),
          textScale: 1.3,
        ),
      );
      await tester.tap(find.text('lib'));
      await tester.pumpAndSettle();
      expect(find.text('مدارهای نمونه'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('بستن'));
      await tester.pumpAndSettle();

      // Query manager sheet
      await tester.pumpWidget(
        wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showQueryManagerSheet(
                    context,
                    schematic: schematic,
                    onAdd: (_) {},
                    onUpdate: (_, _) {},
                    onDelete: (_) {},
                  ),
                  child: const Text('qm'),
                ),
              ),
            ),
          ),
          textScale: 1.3,
        ),
      );
      await tester.tap(find.text('qm'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('بستن'));
      await tester.pumpAndSettle();

      // JSON IO sheet
      await tester.pumpWidget(
        wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () =>
                      showJsonIoDialog(context, currentSchematic: schematic),
                  child: const Text('json'),
                ),
              ),
            ),
          ),
          textScale: 1.3,
        ),
      );
      await tester.tap(find.text('json'));
      await tester.pumpAndSettle();
      expect(find.text('جای‌گذاری'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('بستن'));
      await tester.pumpAndSettle();

      // ErrorBanner & ExplanationStepsList without callback (no nav bar)
      await tester.pumpWidget(
        wrapApp(
          const Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  ErrorBanner(
                    title: 'خطا',
                    message: 'پیام آزمایشی',
                    involvedIds: ['V1'],
                    secondaryLabel: 'کنترل:',
                    secondaryIds: ['E1'],
                  ),
                  ExplanationStepsList(
                    steps: [],
                    shrinkWrap: true,
                    physics: NeverScrollableScrollPhysics(),
                  ),
                ],
              ),
            ),
          ),
          textScale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('step_prev_button')), findsNothing);
      expect(find.byKey(const Key('step_next_button')), findsNothing);
      expect(tester.takeException(), isNull);

      // Auxiliary explain sheet
      final net = core.toNetlist(schematic).netlist;
      final thRes = core.thevenin(net, plus: '2', minus: '0');
      await tester.pumpWidget(
        wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showAuxiliaryExplainSheet(
                    context,
                    kind: AuxiliaryCircuitKind.openCircuit,
                    result: thRes,
                    port: const ['2', '0'],
                  ),
                  child: const Text('aux'),
                ),
              ),
            ),
          ),
          textScale: 1.3,
        ),
      );
      await tester.tap(find.text('aux'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
