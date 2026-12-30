import 'package:circuit_app/main.dart';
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
}
