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

    // Switch preset to supernode
    await tester.tap(find.text('مدار با ابرگره (منبع ولتاژ شناور)'));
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
}
