import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/main.dart';
import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/state/circuit_library_store.dart';
import 'package:circuit_app/theme/app_theme.dart';
import 'package:circuit_app/theme/app_tokens.dart';
import 'package:circuit_app/utils/grid_geometry.dart';
import 'package:circuit_app/utils/numeric_input.dart';
import 'package:circuit_app/utils/wire_currents.dart';
import 'package:circuit_app/widgets/part_inspector_dialog.dart';
import 'package:circuit_app/widgets/schematic_canvas.dart';
import 'package:circuit_app/widgets/schematic_painter.dart';
import 'package:circuit_core/circuit_core.dart' as core;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/workspace_actions.dart';

double _relativeLuminance(Color c) {
  double linearize(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linearize(c.r) +
      0.7152 * linearize(c.g) +
      0.0722 * linearize(c.b);
}

double _contrastRatio(Color fg, Color bg) {
  final l1 = _relativeLuminance(fg);
  final l2 = _relativeLuminance(bg);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

class _ColorRecordingCanvas implements ui.Canvas {
  _ColorRecordingCanvas(this._inner);

  final ui.Canvas _inner;
  final List<int> colors = [];

  @override
  void drawLine(Offset p1, Offset p2, ui.Paint paint) {
    colors.add(paint.color.toARGB32());
    _inner.drawLine(p1, p2, paint);
  }

  @override
  void drawPath(ui.Path path, ui.Paint paint) {
    colors.add(paint.color.toARGB32());
    _inner.drawPath(path, paint);
  }

  @override
  void drawCircle(Offset c, double radius, ui.Paint paint) {
    colors.add(paint.color.toARGB32());
    _inner.drawCircle(c, radius, paint);
  }

  @override
  void drawRRect(ui.RRect rrect, ui.Paint paint) {
    colors.add(paint.color.toARGB32());
    _inner.drawRRect(rrect, paint);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return switch (invocation.memberName) {
      #drawRect => Function.apply(
        _inner.drawRect,
        invocation.positionalArguments,
        invocation.namedArguments,
      ),
      #drawParagraph => Function.apply(
        _inner.drawParagraph,
        invocation.positionalArguments,
        invocation.namedArguments,
      ),
      #save => _inner.save(),
      #restore => _inner.restore(),
      #translate => Function.apply(
        _inner.translate,
        invocation.positionalArguments,
        invocation.namedArguments,
      ),
      #rotate => Function.apply(
        _inner.rotate,
        invocation.positionalArguments,
        invocation.namedArguments,
      ),
      _ => null,
    };
  }
}

void main() {
  group('numeric_input normalization and parsing', () {
    test('normalizes Persian/Arabic digits, decimal, thousands, and minus', () {
      expect(normalizeNumericInput('۴٫۷'), '4.7');
      expect(normalizeNumericInput('١٬٢٣٤٫٥'), '1234.5');
      expect(normalizeNumericInput('  −۱۲٫۵  '), '-12.5');
      expect(normalizeNumericInput('1,5'), '1,5');
    });

    test('parses valid values and rejects plain comma and R <= 0', () {
      expect(parseNumericInput('۴٫۷').value, closeTo(4.7, 1e-12));
      expect(parseNumericInput('−٥').value, closeTo(-5.0, 1e-12));
      expect(parseNumericInput('   ').isEmpty, isTrue);
      expect(parseNumericInput('   ').error, isNull);
      expect(parseNumericInput('1,5').error, isNotNull);
      expect(parseNumericInput('0', mustBePositive: true).error, isNotNull);
      expect(parseNumericInput('-2', mustBePositive: true).error, isNotNull);
    });
  });

  group('PartInspector Phase 2', () {
    Future<PartInspectorAction?> openInspector(
      WidgetTester tester,
      core.Schematic schematic,
      core.SchematicPart part, {
      Size size = const Size(1280, 800),
      double textScale = 1.0,
      EdgeInsets viewInsets = EdgeInsets.zero,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      PartInspectorAction? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              viewInsets: viewInsets,
              textScaler: TextScaler.linear(textScale),
            ),
            child: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    result = await showPartInspectorDialog(
                      context,
                      schematic: schematic,
                      part: part,
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return result;
    }

    testWidgets(
      '4.7 Persian + kΩ stores 4700; 5 mA stores 0.005; unchanged keeps double; empty is null; R<=0 rejected',
      (tester) async {
        // 1. Resistor ۴٫۷ + kΩ => 4700
        final rPart = core.SchematicPart(
          id: 'R1',
          type: core.PartType.r,
          pins: const [core.GridPoint(0, 0), core.GridPoint(4, 0)],
          value: 1000,
        );
        final rSchematic = core.Schematic(
          version: 2,
          parts: [rPart],
          wires: const [],
        );

        PartInspectorAction? action;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    action = await showPartInspectorDialog(
                      context,
                      schematic: rSchematic,
                      part: rPart,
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
          find.byKey(const Key('inspector_value_field')),
          '۴٫۷',
        );
        await tester.tap(find.text('kΩ').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('اعمال تغییرات'));
        await tester.pumpAndSettle();

        expect(action, isA<UpdatePartAction>());
        expect((action! as UpdatePartAction).part.value, equals(4700.0));

        // 2. Current source 5 + mA => 0.005
        final iPart = core.SchematicPart(
          id: 'I1',
          type: core.PartType.i,
          pins: const [core.GridPoint(0, 0), core.GridPoint(0, 4)],
          value: 1.0,
        );
        final iSchematic = core.Schematic(
          version: 2,
          parts: [iPart],
          wires: const [],
        );
        action = null;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    action = await showPartInspectorDialog(
                      context,
                      schematic: iSchematic,
                      part: iPart,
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
        await tester.ensureVisible(find.text('5'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('5'));
        await tester.ensureVisible(find.text('mA').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('mA').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('اعمال تغییرات'));
        await tester.pumpAndSettle();
        expect((action! as UpdatePartAction).part.value, equals(0.005));

        // 3. Unchanged apply preserves exact original double
        const weirdVal = 1.234567890123456e3;
        final exactPart = core.SchematicPart(
          id: 'R2',
          type: core.PartType.r,
          pins: const [core.GridPoint(0, 0), core.GridPoint(4, 0)],
          value: weirdVal,
        );
        final exactSchematic = core.Schematic(
          version: 2,
          parts: [exactPart],
          wires: const [],
        );
        action = null;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    action = await showPartInspectorDialog(
                      context,
                      schematic: exactSchematic,
                      part: exactPart,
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
        await tester.tap(find.text('اعمال تغییرات'));
        await tester.pumpAndSettle();
        expect((action! as UpdatePartAction).part.value, equals(weirdVal));

        // 4. R <= 0 rejected; empty stays null
        action = null;
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('inspector_value_field')),
          '0',
        );
        await tester.tap(find.text('اعمال تغییرات'));
        await tester.pumpAndSettle();
        expect(
          find.text('مقدار مقاومت باید بزرگ‌تر از صفر باشد.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('inspector_value_field')),
          '',
        );
        await tester.tap(find.text('اعمال تغییرات'));
        await tester.pumpAndSettle();
        expect((action! as UpdatePartAction).part.value, isNull);
      },
    );

    testWidgets(
      '360x740 at textScale 1.3 with keyboard inset: no overflow and apply reachable',
      (tester) async {
        final rPart = core.SchematicPart(
          id: 'R1',
          type: core.PartType.r,
          pins: const [core.GridPoint(0, 0), core.GridPoint(4, 0)],
          value: 2000,
        );
        final schematic = core.Schematic(
          version: 2,
          parts: [rPart],
          wires: const [],
        );
        await openInspector(
          tester,
          schematic,
          rPart,
          size: const Size(360, 740),
          textScale: 1.3,
          viewInsets: const EdgeInsets.only(bottom: 260),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('اعمال تغییرات'), findsOneWidget);
        await tester.tap(find.text('اعمال تغییرات'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('WireCurrents', () {
    test('series loop gives exact magnitude and direction', () {
      final preset = sampleCircuits.firstWhere(
        (p) => p.id == 'voltage_divider',
      );
      final analysis = CircuitAnalysisResult.analyze(preset.schematic);
      final wc = WireCurrents.compute(
        schematic: preset.schematic,
        conversion: analysis.conversion!,
        solution: analysis.solution!,
      );
      // 12 V / (2 kΩ + 4 kΩ) = 2 mA clockwise.
      final topSeg = wc.currentForSegment(
        const core.GridPoint(1, 1),
        const core.GridPoint(3, 1),
      );
      expect(topSeg, isNotNull);
      expect(topSeg!.current, closeTo(0.002, 1e-9));
      expect(topSeg.from, equals(const core.GridPoint(1, 1)));
      expect(topSeg.to, equals(const core.GridPoint(3, 1)));
    });

    test('tree-shaped bus with parallel resistors gives distinct currents', () {
      final s = core.Schematic(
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
            pins: const [core.GridPoint(4, 0), core.GridPoint(4, 4)],
            value: 1000, // 10 mA
          ),
          core.SchematicPart(
            id: 'R2',
            type: core.PartType.r,
            pins: const [core.GridPoint(8, 0), core.GridPoint(8, 4)],
            value: 2000, // 5 mA
          ),
          core.SchematicPart(
            id: 'G1',
            type: core.PartType.gnd,
            pins: const [core.GridPoint(0, 4)],
          ),
        ],
        wires: const [
          [core.GridPoint(0, 0), core.GridPoint(8, 0)],
          [core.GridPoint(0, 4), core.GridPoint(8, 4)],
        ],
      );
      final a = CircuitAnalysisResult.analyze(s);
      final wc = WireCurrents.compute(
        schematic: s,
        conversion: a.conversion!,
        solution: a.solution!,
      );
      final first = wc.currentForSegment(
        const core.GridPoint(0, 0),
        const core.GridPoint(4, 0),
      );
      final second = wc.currentForSegment(
        const core.GridPoint(4, 0),
        const core.GridPoint(8, 0),
      );
      expect(first!.current, closeTo(0.015, 1e-9));
      expect(second!.current, closeTo(0.005, 1e-9));
    });

    test('redundant wire loop returns null inside cycle and exact outside', () {
      final s = core.Schematic(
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
            pins: const [core.GridPoint(8, 0), core.GridPoint(8, 4)],
            value: 1000, // 10 mA
          ),
          core.SchematicPart(
            id: 'G1',
            type: core.PartType.gnd,
            pins: const [core.GridPoint(0, 4)],
          ),
        ],
        wires: const [
          [core.GridPoint(0, 0), core.GridPoint(8, 0)],
          [
            core.GridPoint(2, 0),
            core.GridPoint(2, -1),
            core.GridPoint(6, -1),
            core.GridPoint(6, 0),
          ],
          [core.GridPoint(0, 4), core.GridPoint(8, 4)],
        ],
      );
      final a = CircuitAnalysisResult.analyze(s);
      final wc = WireCurrents.compute(
        schematic: s,
        conversion: a.conversion!,
        solution: a.solution!,
      );
      expect(
        wc.currentForSegment(
          const core.GridPoint(2, 0),
          const core.GridPoint(6, 0),
        ),
        isNull,
      );
      final outside = wc.currentForSegment(
        const core.GridPoint(0, 0),
        const core.GridPoint(2, 0),
      );
      expect(outside, isNotNull);
      expect(outside!.current, closeTo(0.010, 1e-9));
    });

    test('two GND symbols joined by a wire return null on that path', () {
      final s = core.Schematic(
        version: 2,
        parts: [
          core.SchematicPart(
            id: 'V1',
            type: core.PartType.v,
            pins: const [core.GridPoint(0, 0), core.GridPoint(0, 4)],
            value: 5,
          ),
          core.SchematicPart(
            id: 'R1',
            type: core.PartType.r,
            pins: const [core.GridPoint(4, 0), core.GridPoint(4, 4)],
            value: 1000,
          ),
          core.SchematicPart(
            id: 'G1',
            type: core.PartType.gnd,
            pins: const [core.GridPoint(0, 4)],
          ),
          core.SchematicPart(
            id: 'G2',
            type: core.PartType.gnd,
            pins: const [core.GridPoint(4, 4)],
          ),
        ],
        wires: const [
          [core.GridPoint(0, 0), core.GridPoint(4, 0)],
          [core.GridPoint(0, 4), core.GridPoint(4, 4)],
        ],
      );
      final a = CircuitAnalysisResult.analyze(s);
      final wc = WireCurrents.compute(
        schematic: s,
        conversion: a.conversion!,
        solution: a.solution!,
      );
      expect(
        wc.currentForSegment(
          const core.GridPoint(0, 4),
          const core.GridPoint(4, 4),
        ),
        isNull,
      );
      final top = wc.currentForSegment(
        const core.GridPoint(0, 0),
        const core.GridPoint(4, 0),
      );
      expect(top!.current, closeTo(0.005, 1e-9));
    });

    test('current source and dependent source polarity match mna sign', () {
      final preset = sampleCircuits.firstWhere((p) => p.id == 'dependent_cccs');
      final a = CircuitAnalysisResult.analyze(preset.schematic);
      final wc = WireCurrents.compute(
        schematic: preset.schematic,
        conversion: a.conversion!,
        solution: a.solution!,
      );
      // F1 = 2 * I(R1) = 10 mA upward into (8,2) -> (8,1) -> (11,1) -> (11,2) into R3.
      final fOut = wc.currentForSegment(
        const core.GridPoint(8, 2),
        const core.GridPoint(8, 1),
      );
      expect(fOut, isNotNull);
      expect(fOut!.current, closeTo(0.010, 1e-9));
      expect(fOut.from, equals(const core.GridPoint(8, 2)));
      expect(fOut.to, equals(const core.GridPoint(8, 1)));
    });
  });

  group(
    'Smart probe, zoom-independent hit test, step highlight, placement undo',
    () {
      testWidgets(
        'hover shows part/wire card, respects switch and node labels, touch long press does not select',
        (tester) async {
          tester.view.physicalSize = const Size(1280, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(const CircuitApp());
          await tester.pumpAndSettle();

          final ivFinder = find.byType(InteractiveViewer);
          final iv = tester.widget<InteractiveViewer>(ivFinder);
          final ivOrigin = tester.getTopLeft(ivFinder);
          final matrix = iv.transformationController!.value;
          final preset = sampleCircuits[0];
          final geometry = GridGeometry.forSchematic(
            preset.schematic,
            minCols: 12,
            minRows: 6,
          );

          final r1 = preset.schematic.parts.firstWhere((p) => p.id == 'R1');
          final midR1 = Offset(
            (geometry.toOffset(r1.pins[0]).dx +
                    geometry.toOffset(r1.pins[1]).dx) /
                2,
            (geometry.toOffset(r1.pins[0]).dy +
                    geometry.toOffset(r1.pins[1]).dy) /
                2,
          );
          final midR1Screen =
              ivOrigin + MatrixUtils.transformPoint(matrix, midR1);

          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: Offset.zero);
          addTearDown(mouse.removePointer);
          await mouse.moveTo(midR1Screen);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('smart_probe_card')), findsOneWidget);

          // Node point probe stays hidden when permanent node labels are ON.
          final n1Pt = geometry.toOffset(const core.GridPoint(1, 1));
          final n1Screen = ivOrigin + MatrixUtils.transformPoint(matrix, n1Pt);
          await mouse.moveTo(n1Screen);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('smart_probe_card')), findsNothing);

          // Disable node labels -> node probe card appears.
          await toggleNodeBadgesFromDrawer(tester, currentlyShown: true);
          await mouse.moveTo(n1Screen);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('smart_probe_card')), findsOneWidget);

          // Turn smart probe OFF -> nothing appears.
          await toggleSmartProbeFromDrawer(tester);
          await mouse.moveTo(midR1Screen);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('smart_probe_card')), findsNothing);

          // Turn back ON, verify touch long press does not change selection.
          await toggleSmartProbeFromDrawer(tester);
          final touch = await tester.startGesture(
            midR1Screen,
            kind: PointerDeviceKind.touch,
          );
          await tester.pump(const Duration(milliseconds: 600));
          expect(
            tester
                .widget<SchematicCanvas>(find.byType(SchematicCanvas))
                .selectedPartId,
            isNull,
          );
          await touch.up();
          await tester.pump(const Duration(seconds: 3));
        },
      );

      testWidgets(
        'hit testing at scales 0.5 and 2.0 uses screen-pixel radius',
        (tester) async {
          final preset = sampleCircuits[0];
          final geometry = GridGeometry.forSchematic(
            preset.schematic,
            minCols: 12,
            minRows: 6,
          );
          final r1 = preset.schematic.parts.firstWhere((p) => p.id == 'R1');
          final midR1 = Offset(
            (geometry.toOffset(r1.pins[0]).dx +
                    geometry.toOffset(r1.pins[1]).dx) /
                2,
            (geometry.toOffset(r1.pins[0]).dy +
                    geometry.toOffset(r1.pins[1]).dy) /
                2,
          );

          for (final scale in [0.5, 2.0]) {
            String? selected;
            await tester.pumpWidget(
              MaterialApp(
                theme: buildAppTheme(Brightness.light),
                home: Scaffold(
                  body: SizedBox(
                    width: 600,
                    height: 400,
                    child: SchematicCanvas(
                      schematic: preset.schematic,
                      onPartSelected: (id) => selected = id,
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final iv = tester.widget<InteractiveViewer>(
              find.byType(InteractiveViewer),
            );
            iv.transformationController!.value = Matrix4.identity()
              ..setEntry(0, 0, scale)
              ..setEntry(1, 1, scale)
              ..setEntry(2, 2, 1.0);
            await tester.pumpAndSettle();

            final origin = tester.getTopLeft(find.byType(InteractiveViewer));
            final hitScreen = origin + midR1 * scale + const Offset(0, 20);
            await tester.tapAt(hitScreen, kind: PointerDeviceKind.touch);
            await tester.pumpAndSettle();
            expect(
              selected,
              equals('R1'),
              reason: 'should hit at scale $scale',
            );
          }
        },
      );

      test(
        'both themes paint cleanly and stepHighlight uses stepHighlight token',
        () {
          final preset = sampleCircuits[0];
          final geometry = GridGeometry.forSchematic(preset.schematic);
          final analysis = CircuitAnalysisResult.analyze(preset.schematic);

          for (final brightness in Brightness.values) {
            final theme = buildAppTheme(brightness);
            final tokens = brightness == Brightness.dark
                ? AppTokens.dark
                : AppTokens.light;
            final painter = SchematicPainter(
              schematic: preset.schematic,
              geometry: geometry,
              colorScheme: theme.colorScheme,
              nodeOfPoint: analysis.conversion?.nodeOfPoint,
              solution: analysis.solution,
              highlightedPartIds: const {'R1'},
              highlightedFromStep: true,
              stepHighlightColor: tokens.stepHighlight,
              wireColor: tokens.wire,
              incompleteColor: tokens.warning,
              incompleteFill: tokens.warningContainer,
            );
            final recorder = ui.PictureRecorder();
            final canvas = _ColorRecordingCanvas(ui.Canvas(recorder));
            painter.paint(canvas, geometry.canvasSize);
            recorder.endRecording().dispose();
            expect(canvas.colors, contains(tokens.stepHighlight.toARGB32()));
          }
        },
      );

      testWidgets('placing resistor on wire cuts wire in one undo/redo step', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = InMemoryCircuitLibraryStore();
        await tester.pumpWidget(CircuitApp(libraryStore: store));
        await tester.pumpAndSettle();

        const json = '''
        {
          "version": 2,
          "parts": [
            {"id": "V1", "type": "V", "pins": [[0, 0], [0, 4]], "value": 10},
            {"id": "R1", "type": "R", "pins": [[6, 0], [6, 4]], "value": 1000},
            {"id": "G1", "type": "GND", "pins": [[0, 4]]}
          ],
          "wires": [
            [[0, 0], [6, 0]],
            [[0, 4], [6, 4]]
          ]
        }
        ''';
        await openJsonFromDrawer(tester);
        await tester.enterText(find.byType(TextField), json);
        await tester.tap(find.text('بارگذاری JSON'));
        await tester.pumpAndSettle();

        SchematicCanvas canvas() =>
            tester.widget<SchematicCanvas>(find.byType(SchematicCanvas));
        final beforeCount = canvas().schematic.parts.length;
        final beforeWires = canvas().schematic.wires.length;

        // Select Resistor tool and place at (2,0) -> (4,0) on top wire.
        await tester.tap(find.byKey(const Key('tool_resistor')));
        await tester.pumpAndSettle();

        final ivFinder = find.byType(InteractiveViewer);
        final iv = tester.widget<InteractiveViewer>(ivFinder);
        final origin = tester.getTopLeft(ivFinder);
        final matrix = iv.transformationController!.value;
        final geometry = GridGeometry.forSchematic(
          canvas().schematic,
          minCols: 14,
          minRows: 8,
        );
        final p1 =
            origin +
            MatrixUtils.transformPoint(
              matrix,
              geometry.toOffset(const core.GridPoint(2, 0)),
            );
        final p2 =
            origin +
            MatrixUtils.transformPoint(
              matrix,
              geometry.toOffset(const core.GridPoint(4, 0)),
            );

        await tester.tapAt(p1);
        await tester.pumpAndSettle();
        await tester.tapAt(p2);
        await tester.pumpAndSettle();

        expect(canvas().schematic.parts.length, equals(beforeCount + 1));
        expect(canvas().schematic.wires.length, equals(beforeWires + 1));

        // Single Undo removes part AND restores original wire.
        await tester.tap(find.byTooltip('واگرد (Undo)'));
        await tester.pumpAndSettle();
        expect(canvas().schematic.parts.length, equals(beforeCount));
        expect(canvas().schematic.wires.length, equals(beforeWires));

        // Single Redo reapplies both.
        await tester.tap(find.byTooltip('ازنو (Redo)'));
        await tester.pumpAndSettle();
        expect(canvas().schematic.parts.length, equals(beforeCount + 1));
        expect(canvas().schematic.wires.length, equals(beforeWires + 1));
      });
    },
  );

  group('WCAG contrast checks', () {
    test('light and dark tokens meet AA/large-text contrast thresholds', () {
      for (final tokens in [AppTokens.light, AppTokens.dark]) {
        // Normal text pairs >= 4.5
        expect(
          _contrastRatio(tokens.ink, tokens.bg),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(tokens.ink, tokens.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(tokens.inkMuted, tokens.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(tokens.inkMuted, tokens.surfaceAlt),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(tokens.onPrimary, tokens.primary),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(tokens.onEmphasis, tokens.emphasis),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(tokens.warning, tokens.warningContainer),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(tokens.success, tokens.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(tokens.error, tokens.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrastRatio(tokens.stepHighlight, tokens.surface),
          greaterThanOrEqualTo(4.5),
        );

        // Large text / icons >= 3.0
        expect(
          _contrastRatio(tokens.onAccent, tokens.accent),
          greaterThanOrEqualTo(3.0),
        );
        expect(
          _contrastRatio(tokens.onSteel, tokens.steel),
          greaterThanOrEqualTo(3.0),
        );
        expect(
          _contrastRatio(tokens.onSand, tokens.sand),
          greaterThanOrEqualTo(3.0),
        );
      }
    });
  });
}
