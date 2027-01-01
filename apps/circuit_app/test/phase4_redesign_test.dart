import 'dart:convert';

import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/main.dart';
import 'package:circuit_app/screens/workspace_screen.dart';
import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/theme/app_theme.dart';
import 'package:circuit_app/utils/grid_geometry.dart';
import 'package:circuit_app/utils/multimeter.dart';
import 'package:circuit_app/widgets/app_toast.dart';
import 'package:circuit_app/widgets/explanation_panel.dart';
import 'package:circuit_app/widgets/schematic_canvas.dart';
import 'package:circuit_app/widgets/schematic_painter.dart';
import 'package:circuit_core/circuit_core.dart' as core;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    '1. Steps tab survives scroll, tab switch, and next/prev without PageStorage crash',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final size in [const Size(1280, 800), const Size(360, 740)]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(const CircuitApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('گام‌به‌گام'));
        await tester.pumpAndSettle();

        // Scroll list so a double scroll offset is written into PageStorage.
        final listScroll = find.descendant(
          of: find.byType(ExplanationStepsList),
          matching: find.byType(Scrollable),
        );
        await tester.drag(listScroll.first, const Offset(0, -180));
        await tester.pumpAndSettle();

        // Switch away and back.
        await tester.tap(find.text('نتایج'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('گام‌به‌گام'));
        await tester.pumpAndSettle();

        // Step forward and back.
        final nextBtn = find.byKey(const Key('step_next_button'));
        await tester.tap(nextBtn);
        await tester.pumpAndSettle();
        await tester.tap(nextBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('step_prev_button')));
        await tester.pumpAndSettle();

        expect(find.byType(ErrorWidget), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('2. View toggles update canvas and stay synced with drawer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    SchematicCanvas canvas() =>
        tester.widget<SchematicCanvas>(find.byType(SchematicCanvas));

    expect(canvas().showNodeBadges, isTrue);
    expect(canvas().showReferenceArrows, isTrue);
    expect(canvas().enableProbe, isTrue);

    await tester.tap(find.byKey(const Key('view_toggle_voltages')));
    await tester.pumpAndSettle();
    expect(canvas().showNodeBadges, isFalse);

    await tester.tap(find.byKey(const Key('view_toggle_arrows')));
    await tester.pumpAndSettle();
    expect(canvas().showReferenceArrows, isFalse);

    await tester.tap(find.byKey(const Key('view_toggle_probe')));
    await tester.pumpAndSettle();
    expect(canvas().enableProbe, isFalse);

    // Toggle back on.
    await tester.tap(find.byKey(const Key('view_toggle_voltages')));
    await tester.pumpAndSettle();
    expect(canvas().showNodeBadges, isTrue);
  });

  test('3. ProbeAnchor separates drawn wire position from logical PinRef', () {
    final schematic = sampleCircuits[0].schematic;
    final analysis = CircuitAnalysisResult.analyze(schematic);
    final conv = analysis.conversion!;
    const geometry = GridGeometry.unbounded();

    // Tap halfway between (5,1) and (7,1) — on the wire connecting R1.b and R2.a.
    final midScene = Offset(
      geometry.origin.dx + 6.0 * geometry.cellSize,
      geometry.origin.dy + 1.0 * geometry.cellSize,
    );
    final wireAnchor = findNearestProbeAnchor(
      schematic: schematic,
      conversion: conv,
      geometry: geometry,
      scenePos: midScene,
      pinRadiusScene: 10.0,
      wireRadiusScene: 20.0,
    );
    expect(wireAnchor, isNotNull);
    expect(wireAnchor!.isWire, isTrue);
    expect(wireAnchor.toOffset(geometry), equals(midScene));
    expect(wireAnchor.pinRef.part, anyOf('R1', 'R2'));

    // Exact pin wins within pin radius.
    final pinScene = geometry.toOffset(const core.GridPoint(3, 1));
    final pinAnchor = findNearestProbeAnchor(
      schematic: schematic,
      conversion: conv,
      geometry: geometry,
      scenePos: pinScene + const Offset(4, 0),
      pinRadiusScene: 10.0,
      wireRadiusScene: 20.0,
    );
    expect(pinAnchor, isNotNull);
    expect(pinAnchor!.isPin, isTrue);
    expect(pinAnchor.pinRef, equals(core.PinRef(part: 'R1', pin: 'a')));
  });

  testWidgets(
    '4. AppToast appears at top, dismisses cleanly, no pending timer',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => AppToast.show(context, 'پیام آزمایشی'),
                  child: const Text('show'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('show'));
      await tester.pump();
      expect(find.byKey(const Key('app_toast')), findsOneWidget);
      expect(find.text('پیام آزمایشی'), findsOneWidget);

      // Replace with second toast.
      await tester.tap(find.text('show'));
      await tester.pump();
      expect(find.byKey(const Key('app_toast')), findsOneWidget);

      // Advance past 3s auto-dismiss.
      await tester.pump(const Duration(seconds: 4));
      expect(find.byKey(const Key('app_toast')), findsNothing);
      AppToast.dismiss();
    },
  );

  testWidgets(
    '5. Dock at 360x740 textScale 1.3 has 7 buttons >=48x48 and opens meter',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(
            size: Size(360, 740),
            textScaler: TextScaler.linear(1.3),
          ),
          child: CircuitApp(),
        ),
      );
      await tester.pumpAndSettle();

      final keys = [
        'tool_select',
        'tool_wire',
        'tool_meter',
        'tool_resistor',
        'tool_voltage',
        'tool_current',
        'tool_more',
      ];
      for (final k in keys) {
        final f = find.byKey(Key(k));
        expect(f, findsOneWidget);
        final size = tester.getSize(f);
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      expect(tester.takeException(), isNull);

      // Open meter from dock.
      await tester.tap(find.byKey(const Key('tool_meter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('multimeter_card')), findsOneWidget);
      // Choosing another tool exits meter.
      await tester.tap(find.byKey(const Key('tool_select')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('multimeter_card')), findsNothing);
    },
  );

  test(
    '6. Unbounded grid & circuit_core accept negative and large coordinates',
    () {
      final negSchematic = core.Schematic(
        version: 2,
        parts: [
          core.SchematicPart(
            id: 'V1',
            type: core.PartType.v,
            pins: const [core.GridPoint(-5, -4), core.GridPoint(-5, 0)],
            value: 10,
          ),
          core.SchematicPart(
            id: 'R1',
            type: core.PartType.r,
            pins: const [core.GridPoint(-5, -4), core.GridPoint(20, -4)],
            value: 1000,
          ),
          core.SchematicPart(
            id: 'G1',
            type: core.PartType.gnd,
            pins: const [core.GridPoint(-5, 0)],
          ),
        ],
        wires: const [
          [
            core.GridPoint(20, -4),
            core.GridPoint(20, 0),
            core.GridPoint(-5, 0),
          ],
        ],
      );

      // JSON round trip preserves negative and large coordinates.
      final decoded = core.Schematic.fromJson(
        jsonDecode(jsonEncode(negSchematic.toJson())),
      );
      expect(decoded, equals(negSchematic));

      final analysis = CircuitAnalysisResult.analyze(decoded);
      expect(analysis.isValid, isTrue);
      expect(analysis.solution!.elementCurrents['R1']!, closeTo(0.01, 1e-6));

      // Unbounded geometry keeps origin fixed at (56,56) with no clamping.
      const geom = GridGeometry.unbounded();
      expect(
        geom.snapToGrid(const Offset(56 - 280, 56 - 224)),
        equals(const core.GridPoint(-5, -4)),
      );
      expect(geom.toOffset(const core.GridPoint(0, 0)), equals(geom.origin));

      // Empty schematic content bounds is a compact 6x4 frame.
      final emptyBounds = SchematicPainter.computeContentBounds(
        schematic: core.Schematic(version: 2, parts: const [], wires: const []),
        geometry: geom,
      );
      expect(emptyBounds.width, closeTo(6 * geom.cellSize, 1e-6));
      expect(emptyBounds.height, closeTo(4 * geom.cellSize, 1e-6));
    },
  );

  testWidgets(
    '7. Accessibility tap target guidelines on workspace in both themes',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final handle = tester.ensureSemantics();
      try {
        for (final brightness in [Brightness.light, Brightness.dark]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: buildAppTheme(brightness),
              home: const Directionality(
                textDirection: TextDirection.rtl,
                child: WorkspaceScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        }
      } finally {
        handle.dispose();
      }
    },
  );
}
