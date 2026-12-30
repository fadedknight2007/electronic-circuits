import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/main.dart';
import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/utils/grid_geometry.dart';
import 'package:circuit_app/widgets/schematic_painter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('WorkspaceScreen renders RTL Persian shell and solves presets',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    expect(find.text('تحلیلگر آموزشی مدارهای الکتریکی'), findsOneWidget);
    expect(find.text('تقسیم‌کننده ولتاژ ساده'), findsOneWidget);
    expect(find.text('تعادل توان برقرار است'), findsOneWidget);

    // Switch to explanation tab
    await tester.tap(find.text('حل تشریحی'));
    await tester.pumpAndSettle();
    expect(find.text('انتخاب گره مرجع (زمین)'), findsOneWidget);

    // Switch preset to supernode (scroll horizontal strip if needed)
    final supernodeChip = find.text('مدار با ابرگره (منبع ولتاژ شناور)');
    await tester.ensureVisible(supernodeChip);
    await tester.pumpAndSettle();
    await tester.tap(supernodeChip);
    await tester.pumpAndSettle();
    expect(find.text('شناسایی ابرگره'), findsOneWidget);
  });

  testWidgets('Edit mode toggles toolbar and opens JSON IO dialog',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('ویرایش مدار'));
    await tester.pumpAndSettle();
    expect(find.text('R مقاومت'), findsOneWidget);
    expect(find.text('حالت ویرایش'), findsOneWidget);

    await tester.tap(find.byTooltip('پاک کردن مدار'));
    await tester.pumpAndSettle();
    expect(find.text('مدار خالی است'), findsAtLeastNWidgets(1));

    // Undo restores the circuit cleanly
    await tester.tap(find.byTooltip('واگرد (Undo)'));
    await tester.pumpAndSettle();
    expect(find.text('تعادل توان برقرار است'), findsOneWidget);

    // Open JSON dialog
    await tester.tap(find.byTooltip('ورود / خروج JSON').first);
    await tester.pumpAndSettle();
    expect(find.text('ورود و خروج JSON مدار'), findsOneWidget);
  });

  testWidgets('Thevenin preset displays Vth, Isc, and Rth cards',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('معادل تونن و نورتون (با بار RL)'));
    await tester.pumpAndSettle();

    expect(find.text('معادل تونن (Thevenin)'), findsOneWidget);
    expect(find.text('معادل نورتون (Norton)'), findsOneWidget);
    expect(find.text('Vth = 6 V'), findsOneWidget);
    expect(find.text('Isc = 5 mA'), findsNWidgets(2));
    expect(find.text('Rth = 1.2 kΩ'), findsNWidgets(2));
  });

  testWidgets('Mobile layout keeps AppBar clean, omits preset label, and exposes overflow menu',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CircuitApp());
    await tester.pumpAndSettle();

    // Compact non-truncating title and no cramped preset strip label.
    expect(find.text('تحلیلگر مدار'), findsOneWidget);
    expect(find.text('تحلیلگر آموزشی مدارهای الکتریکی'), findsNothing);
    expect(find.text('مدارهای نمونه:'), findsNothing);

    // Edit toggle works as compact icon button with >= 44x44 touch target.
    final editToggle = find.byTooltip('ویرایش مدار');
    expect(editToggle, findsOneWidget);
    final editSize = tester.getSize(editToggle);
    expect(editSize.width, greaterThanOrEqualTo(44));
    expect(editSize.height, greaterThanOrEqualTo(44));

    await tester.tap(editToggle);
    await tester.pumpAndSettle();
    expect(find.byTooltip('خروج از حالت ویرایش'), findsOneWidget);
    await tester.tap(find.byTooltip('خروج از حالت ویرایش'));
    await tester.pumpAndSettle();

    // Overflow menu houses badge toggle and JSON IO.
    final moreBtn = find.byTooltip('گزینه‌های بیشتر');
    expect(moreBtn, findsOneWidget);
    await tester.tap(moreBtn);
    await tester.pumpAndSettle();
    expect(find.text('مخفی کردن ولتاژ گره‌ها'), findsOneWidget);
    expect(find.text('ورود / خروج JSON'), findsOneWidget);

    await tester.tap(find.text('مخفی کردن ولتاژ گره‌ها'));
    await tester.pumpAndSettle();

    await tester.tap(moreBtn);
    await tester.pumpAndSettle();
    expect(find.text('نمایش ولتاژ گره‌ها'), findsOneWidget);

    await tester.tap(find.text('ورود / خروج JSON'));
    await tester.pumpAndSettle();
    expect(find.text('ورود و خروج JSON مدار'), findsOneWidget);
  });

  testWidgets('Mobile auto-fits every preset inside viewport and re-fits on resize',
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
      final bottomRight = MatrixUtils.transformPoint(matrix, bounds.bottomRight);

      expect(topLeft.dx, greaterThanOrEqualTo(-0.5),
          reason: '${preset.id} left edge clipped at 360px');
      expect(topLeft.dy, greaterThanOrEqualTo(-0.5),
          reason: '${preset.id} top edge clipped at 360px');
      expect(bottomRight.dx, lessThanOrEqualTo(viewportSize.width + 0.5),
          reason: '${preset.id} right edge clipped at 360px');
      expect(bottomRight.dy, lessThanOrEqualTo(viewportSize.height + 0.5),
          reason: '${preset.id} bottom edge clipped at 360px');
    }

    for (final preset in sampleCircuits) {
      final chip = find.text(preset.title);
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expectPresetFits(preset);
    }

    // Resize to a slightly wider Android phone (412x915) and verify re-fit.
    tester.view.physicalSize = const Size(412, 915);
    await tester.pumpAndSettle();
    expectPresetFits(sampleCircuits.last);
  });

  testWidgets('Mobile selected-part bottom bar avoids truncation with >=44px targets',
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
        ivOrigin + MatrixUtils.transformPoint(iv.transformationController!.value, midCanvas);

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
    expect(tester.getSize(editButton.first).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(editButton.first).height, greaterThanOrEqualTo(44));

    for (final tooltip in [
      'جابه‌جایی پین‌ها (+ / −)',
      'حذف المان',
      'بستن',
    ]) {
      final size = tester.getSize(find.byTooltip(tooltip));
      expect(size.width, greaterThanOrEqualTo(44), reason: '$tooltip width');
      expect(size.height, greaterThanOrEqualTo(44), reason: '$tooltip height');
    }
  });
}
