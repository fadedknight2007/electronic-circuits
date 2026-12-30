import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/main.dart';
import 'package:circuit_app/state/circuit_library_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  DateTime makeClock() {
    var now = DateTime.utc(2026, 12, 30, 12, 0, 0);
    return now;
  }

  InMemoryCircuitLibraryStore createStore() {
    var now = makeClock();
    return InMemoryCircuitLibraryStore(
      clock: () {
        final value = now;
        now = now.add(const Duration(minutes: 1));
        return value;
      },
    );
  }

  testWidgets('Desktop save, empty-name validation, rename, duplicate, delete',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = createStore();
    await tester.pumpWidget(CircuitApp(libraryStore: store));
    await tester.pumpAndSettle();

    // Quick save on untitled preset opens «ذخیره با نام جدید».
    await tester.tap(find.byTooltip('ذخیره'));
    await tester.pumpAndSettle();
    expect(find.text('ذخیره با نام جدید'), findsOneWidget);

    // Inline empty / whitespace-only validation.
    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.widgetWithText(FilledButton, 'ذخیره'));
    await tester.pumpAndSettle();
    expect(find.text('نام مدار نمی‌تواند خالی باشد.'), findsOneWidget);

    // Save with Persian name.
    await tester.enterText(find.byType(TextField), 'مدار اول من');
    await tester.tap(find.widgetWithText(FilledButton, 'ذخیره'));
    await tester.pumpAndSettle();

    // Active saved-circuit name subtly visible in info bar.
    expect(find.text('ذخیره‌شده'), findsOneWidget);
    expect(find.text('مدار اول من'), findsOneWidget);

    // Open library dialog.
    await tester.tap(find.byTooltip('مدارهای ذخیره‌شده'));
    await tester.pumpAndSettle();
    expect(find.text('مدارهای ذخیره‌شده'), findsOneWidget);
    expect(find.text('مدار فعال: مدار اول من'), findsOneWidget);

    // Rename active circuit.
    await tester.tap(find.byTooltip('تغییر نام'));
    await tester.pumpAndSettle();
    expect(find.text('تغییر نام مدار'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'تقسیم‌کننده ذخیره');
    await tester.tap(find.widgetWithText(FilledButton, 'تغییر نام'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('تقسیم‌کننده ذخیره'),
      ),
      findsOneWidget,
    );
    expect(find.text('مدار فعال: تقسیم‌کننده ذخیره'), findsOneWidget);

    // Duplicate entry.
    await tester.tap(find.byTooltip('تکثیر').first);
    await tester.pumpAndSettle();
    expect(find.text('تقسیم‌کننده ذخیره (کپی)'), findsOneWidget);

    // Delete copy with confirmation: first cancel, then confirm.
    await tester.tap(find.byTooltip('حذف').first);
    await tester.pumpAndSettle();
    expect(find.text('تایید حذف مدار'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'لغو'));
    await tester.pumpAndSettle();
    expect(find.text('تقسیم‌کننده ذخیره (کپی)'), findsOneWidget);

    await tester.tap(find.byTooltip('حذف').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
    await tester.pumpAndSettle();
    expect(find.text('تقسیم‌کننده ذخیره (کپی)'), findsNothing);

    // Close dialog and verify renamed active name synced to workspace.
    await tester.tap(find.byTooltip('بستن').last);
    await tester.pumpAndSettle();
    expect(find.text('تقسیم‌کننده ذخیره'), findsOneWidget);
  });

  testWidgets('Unsaved changes confirmation supports cancel, save-and-open, and discard-and-open',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = createStore();
    final divider = sampleCircuits[0].schematic;
    final thevenin = sampleCircuits
        .firstWhere((p) => p.id == 'thevenin_divider')
        .schematic;

    final first = store.seedValid(name: 'مدار الف', schematic: divider);
    store.seedValid(name: 'مدار ب', schematic: thevenin);

    await tester.pumpWidget(CircuitApp(libraryStore: store));
    await tester.pumpAndSettle();

    // Open «مدار الف» first.
    await tester.tap(find.byTooltip('مدارهای ذخیره‌شده'));
    await tester.pumpAndSettle();
    final openButtons = find.text('باز کردن');
    expect(openButtons, findsNWidgets(2));
    // «مدار ب» has newer timestamp -> index 0, «مدار الف» -> index 1.
    await tester.tap(openButtons.at(1));
    await tester.pumpAndSettle();
    expect(find.text('مدار الف'), findsOneWidget);

    // Modify circuit by entering edit mode and clearing it.
    await tester.tap(find.text('ویرایش مدار'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('پاک کردن مدار'));
    await tester.pumpAndSettle();
    expect(find.text('تغییرات ذخیره‌نشده'), findsOneWidget);

    // Open library and try opening «مدار ب» -> 3-option confirmation dialog.
    await tester.tap(find.byTooltip('مدارهای ذخیره‌شده'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('باز کردن').first);
    await tester.pumpAndSettle();
    expect(find.text('تغییرات ذخیره‌نشده'), findsWidgets);
    expect(find.text('لغو'), findsOneWidget);
    expect(find.text('باز کردن بدون ذخیره'), findsOneWidget);
    expect(find.text('ذخیره و باز کردن'), findsOneWidget);

    // 1. Cancel stays in library on «مدار الف».
    await tester.tap(find.text('لغو'));
    await tester.pumpAndSettle();
    expect(find.text('مدار فعال: مدار الف'), findsOneWidget);

    // 2. Save and open saves empty schematic into «مدار الف» and opens «مدار ب».
    await tester.tap(find.text('باز کردن').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ذخیره و باز کردن'));
    await tester.pumpAndSettle();
    expect(find.text('مدار ب'), findsOneWidget);
    final savedFirst = await store.load(first.id);
    expect(savedFirst.schematic.parts, isEmpty);

    // 3. Modify «مدار ب» and choose «باز کردن بدون ذخیره» back to «مدار الف».
    await tester.tap(find.byTooltip('پاک کردن مدار'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('مدارهای ذخیره‌شده'));
    await tester.pumpAndSettle();
    // Now «مدار الف» was saved most recently -> index 0, «مدار ب» -> index 1.
    await tester.tap(find.text('باز کردن').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('باز کردن بدون ذخیره'));
    await tester.pumpAndSettle();
    expect(find.text('مدار الف'), findsOneWidget);

    // Verify «مدار ب» was NOT overwritten.
    final list = await store.list();
    final bEntry = list.firstWhere((e) => e.name == 'مدار ب');
    expect(bEntry.partCount, equals(thevenin.parts.length));
  });

  testWidgets('Corrupt entries show warning badge and can be deleted cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = createStore();
    store.seedCorrupt(
      id: 'corrupt_01',
      name: 'فایل خراب تستی',
      errorMessage: 'ساختار JSON معتبر نیست.',
    );

    await tester.pumpWidget(CircuitApp(libraryStore: store));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('مدارهای ذخیره‌شده'));
    await tester.pumpAndSettle();

    expect(find.text('فایل خراب'), findsOneWidget);
    expect(find.text('فایل خراب تستی'), findsOneWidget);
    expect(find.text('corrupt_01'), findsOneWidget);
    expect(find.text('باز کردن'), findsNothing);
    expect(find.byTooltip('تغییر نام'), findsNothing);
    expect(find.byTooltip('تکثیر'), findsNothing);

    await tester.tap(find.byTooltip('حذف'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
    await tester.pumpAndSettle();
    expect(find.text('فایل خراب تستی'), findsNothing);
    expect(find.text('هنوز مداری ذخیره نشده است.'), findsOneWidget);
  });

  testWidgets('Mobile overflow menu exposes quick save and saved circuits sheet',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = createStore();
    store.seedValid(name: 'مدار موبایل', schematic: sampleCircuits[0].schematic);

    await tester.pumpWidget(CircuitApp(libraryStore: store));
    await tester.pumpAndSettle();

    // AppBar title stays uncluttered on mobile.
    expect(find.text('تحلیلگر مدار'), findsOneWidget);

    await tester.tap(find.byTooltip('گزینه‌های بیشتر'));
    await tester.pumpAndSettle();
    expect(find.text('ذخیره'), findsOneWidget);
    expect(find.text('مدارهای ذخیره‌شده'), findsOneWidget);

    await tester.tap(find.text('مدارهای ذخیره‌شده'));
    await tester.pumpAndSettle();
    expect(find.text('مدار موبایل'), findsOneWidget);

    // Reopen saved circuit from bottom sheet.
    await tester.tap(find.text('باز کردن'));
    await tester.pumpAndSettle();
    expect(find.text('ذخیره‌شده'), findsOneWidget);
    expect(find.text('مدار موبایل'), findsOneWidget);

    // Mobile quick save updates in place.
    await tester.tap(find.byTooltip('گزینه‌های بیشتر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ذخیره'));
    await tester.pumpAndSettle();
    expect(find.text('مدار «مدار موبایل» ذخیره شد.'), findsOneWidget);
  });
}
