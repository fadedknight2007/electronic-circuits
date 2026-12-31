import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/main.dart';
import 'package:circuit_app/state/circuit_library_store.dart';
import 'package:circuit_app/utils/grid_geometry.dart';
import 'package:circuit_app/widgets/schematic_canvas.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/workspace_actions.dart';

void main() {
  testWidgets('redo works after undo and a new edit clears redo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      CircuitApp(libraryStore: InMemoryCircuitLibraryStore()),
    );
    await tester.pumpAndSettle();

    SchematicCanvas canvas() =>
        tester.widget<SchematicCanvas>(find.byType(SchematicCanvas));

    final initialPartCount = canvas().schematic.parts.length;
    expect(initialPartCount, greaterThan(0));

    // Edit 1: clear circuit.
    await clearCircuitFromDrawer(tester);
    expect(canvas().schematic.parts, isEmpty);

    // Undo restores parts and enables redo.
    await tester.tap(find.byTooltip('واگرد (Undo)'));
    await tester.pumpAndSettle();
    expect(canvas().schematic.parts.length, equals(initialPartCount));

    // Redo re-applies the cleared circuit.
    await tester.tap(find.byTooltip('ازنو (Redo)'));
    await tester.pumpAndSettle();
    expect(canvas().schematic.parts, isEmpty);

    // Undo back to initial circuit, then make a new edit (JSON load) -> redo cleared.
    await tester.tap(find.byTooltip('واگرد (Undo)'));
    await tester.pumpAndSettle();
    expect(canvas().schematic.parts.length, equals(initialPartCount));

    final redoBtnBefore = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.redo_rounded),
        matching: find.byType(IconButton),
      ),
    );
    expect(redoBtnBefore.onPressed, isNotNull);

    await openJsonFromDrawer(tester);
    const minimalJson = '''
    {
      "version": 2,
      "parts": [
        {"id": "G1", "type": "GND", "pins": [[1, 1]]}
      ],
      "wires": []
    }
    ''';
    await tester.enterText(find.byType(TextField), minimalJson);
    await tester.tap(find.text('بارگذاری JSON'));
    await tester.pumpAndSettle();

    expect(canvas().schematic.parts.map((p) => p.id), equals(['G1']));

    final redoBtnAfter = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.redo_rounded),
        matching: find.byType(IconButton),
      ),
    );
    expect(redoBtnAfter.onPressed, isNull);
  });

  testWidgets('unsaved guard on sample selection supports all three choices', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = InMemoryCircuitLibraryStore();
    await tester.pumpWidget(CircuitApp(libraryStore: store));
    await tester.pumpAndSettle();

    final firstPreset = sampleCircuits[0];
    final secondPreset = sampleCircuits[1];

    SchematicCanvas canvas() =>
        tester.widget<SchematicCanvas>(find.byType(SchematicCanvas));

    // Make unsaved edits on preset 0.
    await clearCircuitFromDrawer(tester);
    expect(canvas().schematic.parts, isEmpty);

    // 1. Cancel keeps current empty schematic.
    await selectSampleFromDrawer(tester, secondPreset.title);
    expect(find.text('تغییرات ذخیره‌نشده'), findsWidgets);
    await tester.tap(find.text('لغو'));
    await tester.pumpAndSettle();
    expect(canvas().schematic.parts, isEmpty);

    // 2. Save and open: dismissing name dialog aborts load.
    await selectSampleFromDrawer(tester, secondPreset.title);
    await tester.tap(find.text('ذخیره و باز کردن'));
    await tester.pumpAndSettle();
    expect(find.text('ذخیره با نام جدید'), findsOneWidget);
    await tester.tap(find.text('لغو'));
    await tester.pumpAndSettle();
    expect(canvas().schematic.parts, isEmpty);

    // 2b. Save and open: confirming name saves and then opens preset 1.
    await selectSampleFromDrawer(tester, secondPreset.title);
    await tester.tap(find.text('ذخیره و باز کردن'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ذخیره پیش از نمونه');
    await tester.tap(find.widgetWithText(FilledButton, 'ذخیره'));
    await tester.pumpAndSettle();
    expect(canvas().schematic, equals(secondPreset.schematic));
    final savedEntries = await store.list();
    expect(savedEntries.any((e) => e.name == 'ذخیره پیش از نمونه'), isTrue);

    // 3. Discard and open switches without saving.
    await clearCircuitFromDrawer(tester);
    await selectSampleFromDrawer(tester, firstPreset.title);
    await tester.tap(find.text('باز کردن بدون ذخیره'));
    await tester.pumpAndSettle();
    expect(canvas().schematic, equals(firstPreset.schematic));
  });

  testWidgets(
    'canvas transform is unchanged after selecting a part at 360x740',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const CircuitApp());
      await tester.pumpAndSettle();

      final ivFinder = find.byType(InteractiveViewer);
      final iv = tester.widget<InteractiveViewer>(ivFinder);
      final matrixBefore = iv.transformationController!.value.clone();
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
          ivOrigin + MatrixUtils.transformPoint(matrixBefore, midCanvas);

      await tester.tapAt(midScreen);
      await tester.pumpAndSettle();

      expect(find.text('R1 · 2 kΩ'), findsOneWidget);
      final matrixAfter = iv.transformationController!.value;
      expect(matrixAfter.storage, equals(matrixBefore.storage));
    },
  );

  testWidgets('wire selection shows capsule and deletes wire', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    SchematicCanvas canvas() =>
        tester.widget<SchematicCanvas>(find.byType(SchematicCanvas));
    final initialWireCount = canvas().schematic.wires.length;
    expect(initialWireCount, greaterThan(0));

    final ivFinder = find.byType(InteractiveViewer);
    final iv = tester.widget<InteractiveViewer>(ivFinder);
    final ivOrigin = tester.getTopLeft(ivFinder);

    final preset = sampleCircuits[0];
    final geometry = GridGeometry.forSchematic(
      preset.schematic,
      minCols: 12,
      minRows: 6,
    );
    final wire = preset.schematic.wires.first;
    final p0 = geometry.toOffset(wire[0]);
    final p1 = geometry.toOffset(wire[1]);
    final midWireCanvas = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
    final midWireScreen =
        ivOrigin +
        MatrixUtils.transformPoint(
          iv.transformationController!.value,
          midWireCanvas,
        );

    await tester.tapAt(midWireScreen);
    await tester.pumpAndSettle();

    expect(find.byTooltip('حذف سیم'), findsOneWidget);
    await tester.tap(find.byTooltip('حذف سیم'));
    await tester.pumpAndSettle();

    expect(canvas().schematic.wires.length, equals(initialWireCount - 1));
    expect(find.byTooltip('حذف سیم'), findsNothing);
  });

  testWidgets('theme selector in drawer switches MaterialApp themeMode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app().themeMode, equals(ThemeMode.system));

    await openWorkspaceDrawer(tester);
    final darkBtn = find.text('تاریک');
    await tester.ensureVisible(darkBtn);
    await tester.pumpAndSettle();
    await tester.tap(darkBtn);
    await tester.pumpAndSettle();
    expect(app().themeMode, equals(ThemeMode.dark));

    final lightBtn = find.text('روشن');
    await tester.ensureVisible(lightBtn);
    await tester.pumpAndSettle();
    await tester.tap(lightBtn);
    await tester.pumpAndSettle();
    expect(app().themeMode, equals(ThemeMode.light));
  });

  testWidgets(
    '360x740 at textScale 1.3 has no overflow and dock targets >= 48x48',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(const CircuitApp());
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      for (final key in [
        'tool_select',
        'tool_wire',
        'tool_resistor',
        'tool_voltage',
        'tool_current',
        'tool_more',
      ]) {
        final size = tester.getSize(find.byKey(Key(key)));
        expect(size.width, greaterThanOrEqualTo(48), reason: '$key width');
        expect(size.height, greaterThanOrEqualTo(48), reason: '$key height');
      }
    },
  );
}
