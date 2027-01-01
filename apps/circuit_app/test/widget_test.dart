import 'dart:ui' as ui;

import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/main.dart';
import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/state/circuit_library_store.dart';
import 'package:circuit_app/state/schematic_editor.dart';
import 'package:circuit_app/utils/equation_formatter.dart';
import 'package:circuit_app/utils/grid_geometry.dart';
import 'package:circuit_app/utils/typography.dart';
import 'package:circuit_app/widgets/ask_panel.dart';
import 'package:circuit_app/widgets/auxiliary_explain_sheet.dart';
import 'package:circuit_app/widgets/results_panel.dart';
import 'package:circuit_app/widgets/schematic_painter.dart';
import 'package:circuit_core/circuit_core.dart' as core;
import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/workspace_actions.dart';

void main() {
  testWidgets('WorkspaceScreen renders RTL Persian shell and solves presets', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    expect(find.text('تقسیم‌کننده ولتاژ ساده'), findsOneWidget);
    expect(find.text('تعادل توان برقرار است'), findsOneWidget);

    await openWorkspaceDrawer(tester);
    expect(find.text('تحلیلگر آموزشی مدارهای الکتریکی'), findsOneWidget);
    await tester.tapAt(const Offset(10, 400));
    await tester.pumpAndSettle();

    // Switch to explanation tab
    await tester.tap(find.text('گام‌به‌گام'));
    await tester.pumpAndSettle();
    expect(find.text('انتخاب گره مرجع (زمین)'), findsOneWidget);

    // Switch preset to supernode via drawer
    await selectSampleFromDrawer(tester, 'مدار با ابرگره (منبع ولتاژ شناور)');
    expect(find.text('شناسایی ابرگره'), findsOneWidget);
  });

  testWidgets('Dock tools, clear, undo, and JSON IO dialog work', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    for (final key in [
      'tool_select',
      'tool_wire',
      'tool_resistor',
      'tool_voltage',
      'tool_current',
      'tool_more',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget);
    }

    await clearCircuitFromDrawer(tester);
    expect(find.text('مدار خالی است'), findsAtLeastNWidgets(1));

    // Undo restores the circuit cleanly
    await tester.tap(find.byTooltip('واگرد (Undo)'));
    await tester.pumpAndSettle();
    expect(find.text('تعادل توان برقرار است'), findsOneWidget);

    // Open JSON dialog from drawer
    await openJsonFromDrawer(tester);
    expect(find.text('ورود و خروج JSON مدار'), findsOneWidget);
  });

  testWidgets('Thevenin preset displays Vth, Isc, and Rth cards', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    await selectSampleFromDrawer(tester, 'معادل تونن و نورتون (با بار RL)');
    await tester.tap(find.text('پرسش و What-If'));
    await tester.pumpAndSettle();

    expect(find.text('معادل تونن (Thevenin)'), findsOneWidget);
    expect(find.text('معادل نورتون (Norton)'), findsOneWidget);
    expect(find.text('Vth = 6 V'), findsOneWidget);
    expect(find.text('Isc = 5 mA'), findsNWidgets(2));
    expect(find.text('Rth = 1.2 kΩ'), findsNWidgets(2));
  });

  testWidgets(
    'Mobile layout keeps top bar clean and exposes controls in drawer',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        CircuitApp(libraryStore: InMemoryCircuitLibraryStore()),
      );
      await tester.pumpAndSettle();

      // Compact title shows active preset and no inline preset strip.
      expect(find.text('تقسیم‌کننده ولتاژ ساده'), findsOneWidget);
      expect(find.text('تحلیلگر آموزشی مدارهای الکتریکی'), findsNothing);
      expect(find.text('مدارهای نمونه:'), findsNothing);

      for (final tooltip in ['منو', 'واگرد (Undo)', 'ازنو (Redo)', 'ذخیره']) {
        final btn = find.byTooltip(tooltip);
        expect(btn, findsOneWidget);
        final size = tester.getSize(btn);
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }

      // Drawer houses experimental scan chooser, display toggles, and JSON IO.
      await openWorkspaceDrawer(tester);
      expect(find.text('اسکن آزمایشی با دوربین (بتا)'), findsOneWidget);
      expect(find.text('مخفی کردن ولتاژ گره‌ها'), findsOneWidget);
      expect(find.text('ورود / خروج JSON'), findsOneWidget);

      await tester.ensureVisible(find.text('مخفی کردن ولتاژ گره‌ها'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('مخفی کردن ولتاژ گره‌ها'));
      await tester.pumpAndSettle();

      await openWorkspaceDrawer(tester);
      expect(find.text('نمایش ولتاژ گره‌ها'), findsOneWidget);
      await tester.ensureVisible(find.text('ورود / خروج JSON'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ورود / خروج JSON'));
      await tester.pumpAndSettle();
      expect(find.text('ورود و خروج JSON مدار'), findsOneWidget);
    },
  );

  testWidgets(
    'Mobile auto-fits every preset inside viewport and re-fits on resize',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const CircuitApp());
      await tester.pumpAndSettle();

      void expectPresetFits(CircuitPreset preset) {
        final ivFinder = find.byType(InteractiveViewer);
        expect(ivFinder, findsOneWidget);
        final iv = tester.widget<InteractiveViewer>(ivFinder);
        final matrix = iv.transformationController!.value;
        final viewportSize = tester.getSize(ivFinder);

        final geometry = GridGeometry.forSchematic(
          preset.schematic,
          minCols: 12,
          minRows: 6,
        );
        final analysis = CircuitAnalysisResult.analyze(preset.schematic);
        final bounds = SchematicPainter.computeContentBounds(
          schematic: preset.schematic,
          geometry: geometry,
          nodeOfPoint: analysis.conversion?.nodeOfPoint,
          solution: analysis.solution,
          showNodeBadges: true,
        );

        final topLeft = MatrixUtils.transformPoint(matrix, bounds.topLeft);
        final bottomRight = MatrixUtils.transformPoint(
          matrix,
          bounds.bottomRight,
        );

        expect(
          topLeft.dx,
          greaterThanOrEqualTo(-0.5),
          reason: '${preset.id} left edge clipped at 360px',
        );
        expect(
          topLeft.dy,
          greaterThanOrEqualTo(-0.5),
          reason: '${preset.id} top edge clipped at 360px',
        );
        expect(
          bottomRight.dx,
          lessThanOrEqualTo(viewportSize.width + 0.5),
          reason: '${preset.id} right edge clipped at 360px',
        );
        expect(
          bottomRight.dy,
          lessThanOrEqualTo(viewportSize.height + 0.5),
          reason: '${preset.id} bottom edge clipped at 360px',
        );
      }

      for (final preset in sampleCircuits) {
        await selectSampleFromDrawer(tester, preset.title);
        expectPresetFits(preset);
      }

      // Resize to a slightly wider Android phone (412x915) and verify re-fit.
      tester.view.physicalSize = const Size(412, 915);
      await tester.pumpAndSettle();
      expectPresetFits(sampleCircuits.last);
    },
  );

  testWidgets(
    'Mobile selected-part bottom bar avoids truncation with >=44px targets',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const CircuitApp());
      await tester.pumpAndSettle();

      // Tap resistor R1 on the transformed canvas.
      final ivFinder = find.byType(InteractiveViewer);
      final iv = tester.widget<InteractiveViewer>(ivFinder);
      final ivOrigin = tester.getTopLeft(ivFinder);
      final preset = sampleCircuits[0];
      final geometry = GridGeometry.forSchematic(
        preset.schematic,
        minCols: 12,
        minRows: 6,
      );
      final r1 = preset.schematic.parts.firstWhere((p) => p.id == 'R1');
      final a = geometry.toOffset(r1.pins[0]);
      final b = geometry.toOffset(r1.pins[1]);
      final midCanvas = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final midScreen =
          ivOrigin +
          MatrixUtils.transformPoint(
            iv.transformationController!.value,
            midCanvas,
          );

      await tester.tapAt(midScreen);
      await tester.pumpAndSettle();

      expect(find.text('مقاومت'), findsOneWidget);
      expect(find.text('R1 · 2 kΩ'), findsOneWidget);

      for (final finder in [
        find.text('ویرایش'),
        find.byTooltip('جابه‌جایی پین‌ها (+ / −)'),
        find.byTooltip('حذف المان'),
        find.byTooltip('بستن'),
      ]) {
        expect(finder, findsOneWidget);
      }

      final editButton = find.ancestor(
        of: find.text('ویرایش'),
        matching: find.byType(FilledButton),
      );
      expect(tester.getSize(editButton.first).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(editButton.first).height, greaterThanOrEqualTo(48));

      for (final tooltip in ['جابه‌جایی پین‌ها (+ / −)', 'حذف المان', 'بستن']) {
        final size = tester.getSize(find.byTooltip(tooltip));
        expect(size.width, greaterThanOrEqualTo(48), reason: '$tooltip width');
        expect(
          size.height,
          greaterThanOrEqualTo(48),
          reason: '$tooltip height',
        );
      }
    },
  );

  testWidgets('Theme uses bundled Vazirmatn fontFamily', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(
      app.theme?.textTheme.bodyMedium?.fontFamily,
      equals(kPersianFontFamily),
    );
    expect(engineeringTextStyle().fontFamily, equals(kEngineeringFontFamily));
    expect(
      engineeringTextStyle().fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
  });

  testWidgets('Query manager adds, edits, and deletes queries live', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    // Open query manager from AskPanel on voltage divider preset (0 queries)
    await tester.tap(find.text('پرسش و What-If'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مدیریت پرسش‌ها'));
    await tester.pumpAndSettle();
    expect(find.text('مدیریت پرسش‌های مدار'), findsOneWidget);
    expect(
      find.text('هنوز پرسشی برای این مدار تعریف نشده است.'),
      findsOneWidget,
    );

    // Add a current query for the first non-ground element (V1)
    await tester.tap(find.text('افزودن پرسش جدید'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'جریان'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('افزودن پرسش'));
    await tester.pumpAndSettle();

    // Query appears in BOTH the manager list and live ResultsPanel underneath
    expect(find.text('I(V1)'), findsNWidgets(2));
    await tester.tap(find.byTooltip('بستن').last);
    await tester.pumpAndSettle();
    expect(find.text('مدیریت پرسش‌ها (1)'), findsOneWidget);
    expect(find.text('جریان شاخه'), findsOneWidget);
    expect(find.text('I(V1)'), findsOneWidget);

    // Edit the query to power and verify live update in both sheet & panel
    await tester.tap(find.text('مدیریت پرسش‌ها (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('ویرایش پرسش'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'توان'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ذخیره تغییرات'));
    await tester.pumpAndSettle();
    expect(find.text('P(V1)'), findsNWidgets(2));

    // Delete the query and verify removal
    await tester.tap(find.byTooltip('حذف پرسش'));
    await tester.pumpAndSettle();
    expect(
      find.text('هنوز پرسشی برای این مدار تعریف نشده است.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('بستن').last);
    await tester.pumpAndSettle();
    expect(find.text('مدیریت پرسش‌ها'), findsOneWidget);
    expect(find.text('توان شاخه'), findsNothing);
  });

  testWidgets('Thevenin auxiliary explain buttons open step-by-step modals', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    await selectSampleFromDrawer(tester, 'معادل تونن و نورتون (با بار RL)');
    await tester.tap(find.text('پرسش و What-If'));
    await tester.pumpAndSettle();

    // Open-circuit modal
    final openBtn = find.text('مراحل مدار باز').first;
    await tester.ensureVisible(openBtn);
    await tester.pumpAndSettle();
    await tester.tap(openBtn);
    await tester.pumpAndSettle();
    expect(find.text('مراحل مدار باز (محاسبه Vth)'), findsOneWidget);
    expect(find.text('Vth = 6 V'), findsWidgets);
    expect(find.text('انتخاب گره مرجع (زمین)'), findsOneWidget);
    await tester.tap(find.byTooltip('بستن').last);
    await tester.pumpAndSettle();

    // Short-circuit modal
    final shortBtn = find.text('مراحل اتصال کوتاه').first;
    await tester.ensureVisible(shortBtn);
    await tester.pumpAndSettle();
    await tester.tap(shortBtn);
    await tester.pumpAndSettle();
    expect(find.text('مراحل اتصال کوتاه (محاسبه Isc)'), findsOneWidget);
    expect(find.text('Isc = 5 mA'), findsWidgets);
    expect(find.text('انتخاب گره مرجع (زمین)'), findsOneWidget);
    await tester.tap(find.byTooltip('بستن').last);
    await tester.pumpAndSettle();

    // Test-source modal
    final testBtn = find.text('مراحل منبع تست').first;
    await tester.ensureVisible(testBtn);
    await tester.pumpAndSettle();
    await tester.tap(testBtn);
    await tester.pumpAndSettle();
    expect(find.text('مراحل منبع تست (محاسبه Rth)'), findsOneWidget);
    expect(find.text('Rth = 1.2 kΩ'), findsWidgets);
    expect(find.text('انتخاب گره مرجع (زمین)'), findsOneWidget);
  });

  testWidgets(
    'Auxiliary explain sheet gracefully handles unsolvable sub-circuit',
    (WidgetTester tester) async {
      // Ideal voltage source across port -> shortCircuit has a voltage source loop.
      final base = core.Netlist(
        ground: '0',
        elements: [
          core.Element(
            id: 'V1',
            type: core.ElementType.v,
            nodes: const ['1', '0'],
            value: 5.0,
          ),
        ],
      );
      final result = core.thevenin(base, plus: '1', minus: '0');
      expect(result.isc, isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: kPersianFontFamily),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showAuxiliaryExplainSheet(
                    context,
                    kind: AuxiliaryCircuitKind.shortCircuit,
                    result: result,
                    port: const ['1', '0'],
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('این مدار کمکی قابل حل نیست'), findsOneWidget);
      expect(find.text('Isc = تعریف‌نشده'), findsOneWidget);
    },
  );

  testWidgets('Vazirmatn OFL license is declared and registered', (
    WidgetTester tester,
  ) async {
    registerVazirmatnLicense();
    final entries = await LicenseRegistry.licenses.toList();
    final vazirEntries = entries.where((e) => e.packages.contains('vazirmatn'));
    expect(vazirEntries, isNotEmpty);
    final text = vazirEntries
        .expand((e) => e.paragraphs)
        .map((p) => p.text)
        .join('\n');
    expect(text, contains('SIL Open Font License'));
    expect(text, contains('Vazirmatn'));
  });

  testWidgets('Reference arrow toggle works on desktop and mobile layouts', (
    WidgetTester tester,
  ) async {
    SchematicPainter currentPainter() {
      final paints = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
      return paints.map((w) => w.painter).whereType<SchematicPainter>().single;
    }

    // Desktop drawer toggle
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    expect(currentPainter().showReferenceArrows, isTrue);
    await toggleReferenceArrowsFromDrawer(tester, currentlyShown: true);
    expect(currentPainter().showReferenceArrows, isFalse);
    await toggleReferenceArrowsFromDrawer(tester, currentlyShown: false);
    expect(currentPainter().showReferenceArrows, isTrue);

    // Mobile drawer toggle
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();

    await toggleReferenceArrowsFromDrawer(tester, currentlyShown: true);
    expect(currentPainter().showReferenceArrows, isFalse);

    await toggleReferenceArrowsFromDrawer(tester, currentlyShown: false);
    expect(currentPainter().showReferenceArrows, isTrue);
  });

  testWidgets(
    'All two-terminal elements render pin-order arrows and +/- polarity after JSON load',
    (WidgetTester tester) async {
      // Helper: count line segments drawn on each side of a part via a lightweight
      // PictureRecorder-backed custom recording Canvas.
      List<(Offset, Offset)> recordLines(
        core.Schematic schematic, {
        required bool showReferenceArrows,
      }) {
        final geometry = GridGeometry.forSchematic(
          schematic,
          minCols: 12,
          minRows: 6,
        );
        final painter = SchematicPainter(
          schematic: schematic,
          geometry: geometry,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F4C81)),
          showReferenceArrows: showReferenceArrows,
          showNodeBadges: false,
          showGrid: false,
        );
        final recorder = ui.PictureRecorder();
        final canvas = _RecordingLineCanvas(ui.Canvas(recorder));
        painter.paint(canvas, geometry.canvasSize);
        recorder.endRecording().dispose();
        return canvas.lines;
      }

      // 1. Every two-terminal PartType gains an arrow (2 lines) + polarity (+: 2, −: 1)
      //    = 5 extra drawn line segments when showReferenceArrows is enabled.
      for (final type in core.PartType.values) {
        if (type == core.PartType.gnd) continue;
        final s = core.Schematic(
          version: 2,
          parts: [
            core.SchematicPart(
              id: 'P1',
              type: type,
              pins: const [core.GridPoint(2, 2), core.GridPoint(6, 2)],
              value: 10,
              control: type.controlKind == core.ControlKind.voltage
                  ? core.SchematicControl.voltage([
                      core.PinRef(part: 'P1', pin: 'a'),
                      core.PinRef(part: 'P1', pin: 'b'),
                    ])
                  : type.controlKind == core.ControlKind.current
                  ? core.SchematicControl.current('P1')
                  : null,
            ),
          ],
          wires: const [],
        );

        final withArrows = recordLines(s, showReferenceArrows: true);
        final withoutArrows = recordLines(s, showReferenceArrows: false);
        expect(
          withArrows.length - withoutArrows.length,
          equals(5),
          reason: '${type.jsonName} should draw reference arrow + +/- polarity',
        );
      }

      // 2. After JSON round-trip with reversed pins [b, a], arrow tip and +/−
      //    swap sides to follow the JSON pin order.
      const rawJsonForward = '''
    {
      "version": 2,
      "parts": [
        {"id": "R1", "type": "R", "pins": [[2, 2], [6, 2]], "value": 1000},
        {"id": "G1", "type": "GND", "pins": [[2, 2]]}
      ],
      "wires": []
    }
    ''';
      const rawJsonReversed = '''
    {
      "version": 2,
      "parts": [
        {"id": "R1", "type": "R", "pins": [[6, 2], [2, 2]], "value": 1000},
        {"id": "G1", "type": "GND", "pins": [[2, 2]]}
      ],
      "wires": []
    }
    ''';

      final forward = SchematicEditor.fromJsonString(rawJsonForward);
      final reversed = SchematicEditor.fromJsonString(rawJsonReversed);

      final fGeom = GridGeometry.forSchematic(forward, minCols: 12, minRows: 6);
      final rGeom = GridGeometry.forSchematic(
        reversed,
        minCols: 12,
        minRows: 6,
      );
      final midX =
          (fGeom.toOffset(const core.GridPoint(2, 2)).dx +
              fGeom.toOffset(const core.GridPoint(6, 2)).dx) /
          2;

      final fWith = recordLines(forward, showReferenceArrows: true);
      final fWithout = recordLines(forward, showReferenceArrows: false);
      final rWith = recordLines(reversed, showReferenceArrows: true);
      final rWithout = recordLines(reversed, showReferenceArrows: false);

      final fExtra = fWith.where((l) => !fWithout.contains(l)).toList();
      final rExtra = rWith.where((l) => !rWithout.contains(l)).toList();

      // Extra 5 segments: [arrowWing1, arrowWing2, plusH, plusV, minusH].
      // In forward ([2,2] -> [6,2]), + is left of midX and − is right of midX.
      // In reversed ([6,2] -> [2,2]), + is right of midX and − is left of midX.
      // Note: arrow wings are drawn in local rotated space, while +/− are in
      // canvas space (last 3 segments).
      expect(fExtra.length, equals(5));
      expect(rExtra.length, equals(5));
      expect(fExtra[2].$1.dx, lessThan(midX));
      expect(fExtra[4].$1.dx, greaterThan(midX));
      expect(rExtra[2].$1.dx, greaterThan(midX));
      expect(rExtra[4].$1.dx, lessThan(midX));

      // Verify arrow tip points toward pin b in canvas space by transforming
      // the local arrow chevron endpoints using the recorded canvas transform.
      final fArrowTip = fExtra[0].$2;
      final rArrowTip = rExtra[0].$2;
      expect(fArrowTip.dx, greaterThan(fExtra[0].$1.dx));
      expect(rArrowTip.dx, lessThan(rExtra[0].$1.dx));
      expect(
        rGeom.toOffset(reversed.parts.first.pins[0]).dx,
        greaterThan(rGeom.toOffset(reversed.parts.first.pins[1]).dx),
      );
    },
  );

  testWidgets(
    'Negative currents keep minus sign and show Persian opposite-direction note',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Reuse thevenin_divider where V1 has negative current (active source),
      // query I(V1) directly, and reverse the Thevenin port so Isc = -5 mA.
      final base = sampleCircuits
          .firstWhere((p) => p.id == 'thevenin_divider')
          .schematic;
      final schematic = SchematicEditor.replaceQueries(base, [
        core.SchematicCurrentQuery('V1'),
        core.SchematicTheveninQuery(
          [
            core.PinRef(part: 'G1', pin: 'g'),
            core.PinRef(part: 'RL', pin: 'a'),
          ],
          exclude: const ['RL'],
        ),
      ]);

      final analysis = CircuitAnalysisResult.analyze(schematic);
      expect(analysis.isValid, isTrue);
      final v1Current = analysis.solution!.elementCurrents['V1']!;
      expect(v1Current, isNegative);
      final v1CurrentText = formatCurrent(v1Current);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: kPersianFontFamily),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Column(
                children: [
                  Expanded(child: ResultsPanel(analysis: analysis)),
                  Expanded(child: AskPanel(analysis: analysis)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Negative sign preserved in both query card (AskPanel) and branch table row (ResultsPanel).
      expect(find.text(v1CurrentText), findsNWidgets(2));
      // Persian note shown for negative current in query card AND V1 table row
      // (R1, R2, RL all have positive current so they must NOT show the note).
      expect(find.text(kNegativeCurrentNote), findsNWidgets(2));
      // Reversed Thevenin port yields negative Isc and shows the Isc note.
      expect(find.text('Isc = -5 mA'), findsOneWidget);
      expect(find.text('جهت واقعی Isc خلاف پیکان مرجع'), findsOneWidget);
    },
  );
}

class _RecordingLineCanvas implements ui.Canvas {
  _RecordingLineCanvas(this._inner);

  final ui.Canvas _inner;
  final List<(Offset, Offset)> lines = [];
  final List<Matrix4> _stack = [Matrix4.identity()];

  Matrix4 get _current => _stack.last;

  @override
  void save() {
    _stack.add(_current.clone());
    _inner.save();
  }

  @override
  void restore() {
    if (_stack.length > 1) _stack.removeLast();
    _inner.restore();
  }

  @override
  void translate(double dx, double dy) {
    _current.translateByDouble(dx, dy, 0.0, 1.0);
    _inner.translate(dx, dy);
  }

  @override
  void rotate(double radians) {
    _current.rotateZ(radians);
    _inner.rotate(radians);
  }

  @override
  void drawLine(Offset p1, Offset p2, ui.Paint paint) {
    lines.add((
      MatrixUtils.transformPoint(_current, p1),
      MatrixUtils.transformPoint(_current, p2),
    ));
    _inner.drawLine(p1, p2, paint);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    switch (invocation.memberName) {
      case #drawRect:
        _inner.drawRect(
          invocation.positionalArguments[0] as Rect,
          invocation.positionalArguments[1] as ui.Paint,
        );
        return null;
      case #drawRRect:
        _inner.drawRRect(
          invocation.positionalArguments[0] as ui.RRect,
          invocation.positionalArguments[1] as ui.Paint,
        );
        return null;
      case #drawCircle:
        _inner.drawCircle(
          invocation.positionalArguments[0] as Offset,
          invocation.positionalArguments[1] as double,
          invocation.positionalArguments[2] as ui.Paint,
        );
        return null;
      case #drawPath:
        _inner.drawPath(
          invocation.positionalArguments[0] as ui.Path,
          invocation.positionalArguments[1] as ui.Paint,
        );
        return null;
      case #drawParagraph:
        _inner.drawParagraph(
          invocation.positionalArguments[0] as ui.Paragraph,
          invocation.positionalArguments[1] as Offset,
        );
        return null;
      default:
        return null;
    }
  }
}
