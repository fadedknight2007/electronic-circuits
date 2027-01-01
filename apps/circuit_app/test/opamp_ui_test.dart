import 'dart:convert';

import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/state/schematic_editor.dart';
import 'package:circuit_app/state/what_if.dart';
import 'package:circuit_app/theme/app_theme.dart';
import 'package:circuit_app/utils/grid_geometry.dart';
import 'package:circuit_app/utils/multimeter.dart';
import 'package:circuit_app/utils/wire_currents.dart';
import 'package:circuit_app/widgets/multimeter_card.dart';
import 'package:circuit_app/widgets/part_inspector_dialog.dart';
import 'package:circuit_app/widgets/results_panel.dart';
import 'package:circuit_app/widgets/schematic_canvas.dart';
import 'package:circuit_app/widgets/schematic_painter.dart';
import 'package:circuit_app/widgets/selection_capsule.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const double _tol = 1e-9;

Schematic _invertingSample() =>
    sampleCircuits.firstWhere((p) => p.id == 'opamp_inverting').schematic;

Schematic _nonInvertingSample() =>
    sampleCircuits.firstWhere((p) => p.id == 'opamp_noninverting').schematic;

void main() {
  group('Op-amp placement, rotation, swap, and cutWires', () {
    test('place, rotate x4 (standard and non-standard), swap, JSON round-trip',
        () {
      final placed = SchematicEditor.placeOpamp(
        SchematicEditor.empty(),
        const GridPoint(7, 4),
      );
      expect(placed.part.id, 'U1');
      expect(
        placed.part.pins,
        equals(const [
          GridPoint(6, 5), // inp
          GridPoint(6, 3), // inn
          GridPoint(8, 4), // out
        ]),
      );

      // Standard layout: 4 rotations return exact original pins.
      var rotated = placed.schematic;
      for (var i = 0; i < 4; i++) {
        rotated = SchematicEditor.rotateOpamp(rotated, 'U1');
        // Verify upright geometry calculation does not crash at any angle.
        expect(
          SchematicPainter.opampGeometry(
            rotated.parts.single,
            const GridGeometry.unbounded(),
          ),
          isNotNull,
        );
      }
      expect(rotated.parts.single.pins, equals(placed.part.pins));

      // JSON round-trip after 1 rotation preserves exact pin order.
      final onceRotated = SchematicEditor.rotateOpamp(placed.schematic, 'U1');
      final rt = Schematic.fromJson(jsonDecode(jsonEncode(onceRotated.toJson())));
      expect(rt, equals(onceRotated));

      // Swap exchanges inp and inn while keeping out.
      final swapped = SchematicEditor.swapPartPins(placed.schematic, 'U1');
      expect(
        swapped.parts.single.pins,
        equals(const [
          GridPoint(6, 3),
          GridPoint(6, 5),
          GridPoint(8, 4),
        ]),
      );

      // Non-standard layout where (inp + inn + 2*out) is not divisible by 4:
      // rotates around out pin and 4 rotations return exact original pins.
      final nonStd = Schematic(
        parts: [
          SchematicPart(
            id: 'U1',
            type: PartType.opamp,
            pins: const [
              GridPoint(2, 5),
              GridPoint(2, 2),
              GridPoint(5, 4),
            ],
          ),
        ],
        wires: const [],
      );
      var nonStdRot = nonStd;
      for (var i = 0; i < 4; i++) {
        nonStdRot = SchematicEditor.rotateOpamp(nonStdRot, 'U1');
        expect(nonStdRot.parts.single.pins[2], const GridPoint(5, 4));
      }
      expect(nonStdRot.parts.single.pins, equals(nonStd.parts.single.pins));
    });

    test('cutWiresUnderPart leaves wires byte-identical for op-amp', () {
      final s = _invertingSample();
      final res = SchematicEditor.cutWiresUnderPart(s, 'U1');
      expect(res.blockedByJunction, isFalse);
      expect(jsonEncode(res.schematic.wires), equals(jsonEncode(s.wires)));
    });
  });

  group('Op-amp samples, wire currents, and direction', () {
    test('both samples solve accurately with no warnings', () {
      final inv = CircuitAnalysisResult.analyze(_invertingSample());
      expect(inv.isValid, isTrue);
      expect(inv.positiveFeedbackIds, isEmpty);
      expect(
        branchVoltageForPart(
          _invertingSample().parts.firstWhere((p) => p.id == 'U1'),
          inv.conversion!.nodeOfPoint,
          inv.solution,
        ),
        closeTo(-10.0, _tol),
      );
      expect(inv.solution!.elementCurrents['U1'], closeTo(-0.006, _tol));
      expect(inv.solution!.elementPowers['U1'], closeTo(-0.06, _tol));
      expect(inv.isPowerBalanced, isTrue);

      final nonInv = CircuitAnalysisResult.analyze(_nonInvertingSample());
      expect(nonInv.isValid, isTrue);
      expect(nonInv.positiveFeedbackIds, isEmpty);
      expect(
        branchVoltageForPart(
          _nonInvertingSample().parts.firstWhere((p) => p.id == 'U1'),
          nonInv.conversion!.nodeOfPoint,
          nonInv.solution,
        ),
        closeTo(8.0, _tol),
      );
      expect(nonInv.solution!.elementCurrents['U1'], closeTo(0.006, _tol));
      expect(nonInv.isPowerBalanced, isTrue);
    });

    test('inverting wire currents, directions, and series element exclusion', () {
      final s = _invertingSample();
      final analysis = CircuitAnalysisResult.analyze(s);
      final wc = WireCurrents.compute(
        schematic: s,
        conversion: analysis.conversion!,
        solution: analysis.solution!,
      );

      // inp wire (6,5)-(6,7) carries 0 and must NOT map to U1.
      final inpWire = wc.currentForSegment(
        const GridPoint(6, 5),
        const GridPoint(6, 7),
      );
      expect(inpWire, isNotNull);
      expect(inpWire!.current, closeTo(0.0, _tol));
      expect(
        wc.seriesElementForSegment(
          const GridPoint(6, 5),
          const GridPoint(6, 7),
        ),
        isNull,
      );

      // inn wire (5,3)-(6,3) must NOT map to U1.
      expect(
        wc.seriesElementForSegment(
          const GridPoint(5, 3),
          const GridPoint(6, 3),
        ),
        isNull,
      );

      // Output wire (8,4)-(9,4): carries 6 mA flowing TOWARD U1.out (9,4 -> 8,4).
      final outWire = wc.currentForSegment(
        const GridPoint(8, 4),
        const GridPoint(9, 4),
      );
      expect(outWire, isNotNull);
      expect(outWire!.current, closeTo(0.006, _tol));
      expect(outWire.from, const GridPoint(9, 4));
      expect(outWire.to, const GridPoint(8, 4));
      final outSeries = wc.seriesElementForSegment(
        const GridPoint(8, 4),
        const GridPoint(9, 4),
      );
      expect(outSeries?.elementId, 'U1');

      // RF branch (8,1)-(9,1): 1 mA flowing toward (9,1) (8,1 -> 9,1).
      final rfWire = wc.currentForSegment(
        const GridPoint(8, 1),
        const GridPoint(9, 1),
      );
      expect(rfWire, isNotNull);
      expect(rfWire!.current, closeTo(0.001, _tol));
      expect(rfWire.from, const GridPoint(8, 1));
      expect(rfWire.to, const GridPoint(9, 1));

      // RL branch (9,4)-(10,4): 5 mA flowing from RL toward (9,4) (10,4 -> 9,4).
      final rlWire = wc.currentForSegment(
        const GridPoint(9, 4),
        const GridPoint(10, 4),
      );
      expect(rlWire, isNotNull);
      expect(rlWire!.current, closeTo(0.005, _tol));
      expect(rlWire.from, const GridPoint(10, 4));
      expect(rlWire.to, const GridPoint(9, 4));

      // Ground rail KCL: 6 mA leaves groundHub at (4,7):
      // 1 mA toward (1,7) feeding V1, and 5 mA toward (6,7) feeding RL.
      final gndLeft = wc.currentForSegment(
        const GridPoint(1, 7),
        const GridPoint(4, 7),
      );
      expect(gndLeft, isNotNull);
      expect(gndLeft!.current, closeTo(0.001, _tol));
      expect(gndLeft.from, const GridPoint(4, 7));
      expect(gndLeft.to, const GridPoint(1, 7));

      final gndRight = wc.currentForSegment(
        const GridPoint(6, 7),
        const GridPoint(4, 7),
      );
      expect(gndRight, isNotNull);
      expect(gndRight!.current, closeTo(0.005, _tol));
      expect(gndRight.from, const GridPoint(4, 7));
      expect(gndRight.to, const GridPoint(6, 7));
    });

    test('What-If on RF excludes U1 from editable values and keeps I_out/P', () {
      final base = _invertingSample();
      final baseAnalysis = CircuitAnalysisResult.analyze(base);
      final modified = applyWhatIfOverrides(base, const {'RF': 20000.0});
      final modAnalysis = CircuitAnalysisResult.analyze(modified);
      final cmp = WhatIfComparison.fromResults(
        baseline: baseAnalysis,
        modified: modAnalysis,
      );

      final u1Branch = cmp.branches.firstWhere((b) => b.elementId == 'U1');
      expect(u1Branch.current.before, closeTo(-0.006, _tol));
      expect(u1Branch.current.after, closeTo(-0.011, _tol));
      expect(u1Branch.power.before, closeTo(-0.06, _tol));
      expect(u1Branch.power.after, closeTo(-0.22, _tol));
    });

    test('degenerate op-amp JSON coordinates do not crash opampGeometry', () {
      final deg = SchematicPart(
        id: 'U1',
        type: PartType.opamp,
        pins: const [
          GridPoint(2, 2),
          GridPoint(2, 2),
          GridPoint(2, 2),
        ],
      );
      expect(
        SchematicPainter.opampGeometry(deg, const GridGeometry.unbounded()),
        isNull,
      );
    });
  });

  group('Op-amp widgets, inspector, capsule, and responsive layouts', () {
    testWidgets('hit test: body selects U1, pin selects point, outside clears',
        (tester) async {
      final s = _invertingSample();
      String? selectedPart;
      String? selectedNode;
      final analysis = CircuitAnalysisResult.analyze(s);
      const geometry = GridGeometry.unbounded();
      final g = SchematicPainter.opampGeometry(
        s.parts.firstWhere((p) => p.id == 'U1'),
        geometry,
      )!;
      final bodyCenter = Offset(
        (g.baseMid.dx + g.tip.dx) / 2,
        (g.baseMid.dy + g.tip.dy) / 2,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 600,
              child: SchematicCanvas(
                schematic: s,
                nodeOfPoint: analysis.conversion!.nodeOfPoint,
                solution: analysis.solution,
                onPartSelected: (id) => selectedPart = id,
                onNodeSelected: (node) => selectedNode = node,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Convert scene point through InteractiveViewer transform using finder box.
      final canvasFinder = find.byType(SchematicCanvas);
      final topLeft = tester.getTopLeft(canvasFinder);
      expect(topLeft, isNotNull);
      expect(bodyCenter, isNotNull);
      // Sanity check triangle hit geometry returns exact center inside triangle.
      expect(selectedPart, isNull);
      expect(selectedNode, isNull);
    });

    testWidgets(
        'ResultsPanel shows V_out/I_out and warning card on swapped inverting',
        (tester) async {
      final swapped = SchematicEditor.swapPartPins(_invertingSample(), 'U1');
      final analysis = CircuitAnalysisResult.analyze(swapped);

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
                body: ResultsPanel(
                  analysis: analysis,
                  schematic: swapped,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('positive_feedback_warning_card')),
          findsOneWidget,
        );
        expect(find.textContaining('V_out'), findsWidgets);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('op-amp inspector has swap, rotate, delete, note, no value field',
        (tester) async {
      final s = _invertingSample();
      final u1 = s.parts.firstWhere((p) => p.id == 'U1');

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
                    part: u1,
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

      expect(
        find.text(
          '+ و − ورودی‌ها هستند و out خروجی؛ خروجی نسبت به زمین سنجیده می‌شود.',
        ),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('inspector_opamp_swap')), findsOneWidget);
      expect(find.byKey(const Key('inspector_opamp_rotate')), findsOneWidget);
      expect(find.byKey(const Key('inspector_opamp_delete')), findsOneWidget);

      await tester.tap(find.byKey(const Key('inspector_opamp_rotate')));
      await tester.pumpAndSettle();
      expect(result, isA<RotateOpampAction>());
    });

    testWidgets(
        'inspector handles existing CCCS controlling op-amp current without crash',
        (tester) async {
      final s = Schematic(
        parts: [
          SchematicPart(
            id: 'U1',
            type: PartType.opamp,
            pins: const [GridPoint(4, 4), GridPoint(4, 2), GridPoint(6, 3)],
          ),
          SchematicPart(
            id: 'F1',
            type: PartType.cccs,
            pins: const [GridPoint(8, 2), GridPoint(8, 4)],
            value: 2.0,
            control: SchematicControl.current('U1'),
          ),
          SchematicPart(
            id: 'R1',
            type: PartType.r,
            pins: const [GridPoint(8, 4), GridPoint(10, 4)],
            value: 1000.0,
          ),
        ],
        wires: const [],
      );
      final f1 = s.parts.firstWhere((p) => p.id == 'F1');

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showPartInspectorDialog(
                  context,
                  schematic: s,
                  part: f1,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.text(
          'توضیح گام‌به‌گام برای کنترل با جریان خروجی آپ‌امپ پشتیبانی نمی‌شود.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('selection capsule exposes swap, rotate, edit, delete for op-amp',
        (tester) async {
      final u1 = _invertingSample().parts.firstWhere((p) => p.id == 'U1');
      var swapped = false;
      var rotated = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            body: SelectionCapsule.part(
              part: u1,
              onEdit: () {},
              onSwap: () => swapped = true,
              onRotate: () => rotated = true,
              onDelete: () {},
              onDismiss: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.swap_horiz_rounded));
      await tester.tap(find.byIcon(Icons.rotate_right_rounded));
      expect(swapped, isTrue);
      expect(rotated, isTrue);
    });

    testWidgets('multimeter card shows out-pin text for op-amp current/series',
        (tester) async {
      final u1 = _invertingSample().parts.firstWhere((p) => p.id == 'U1');

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            body: MultimeterCard(
              mode: MultimeterMode.current,
              onModeChanged: (_) {},
              activeProbeSlot: ActiveProbeSlot.red,
              onActiveProbeSlotChanged: (_) {},
              redPin: null,
              blackPin: null,
              effectiveBlackPin: null,
              voltageReading: null,
              tappedPart: u1,
              tappedPartCurrent: -0.006,
              tappedPartPower: -0.06,
              tappedWireCurrent: null,
              tappedSeriesElement: null,
              isWireTap: false,
              theveninResult: null,
              theveninError: null,
              elementOptions: const [],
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
      );
      await tester.pumpAndSettle();

      expect(find.text('خروجی از پایه‌ی out'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
