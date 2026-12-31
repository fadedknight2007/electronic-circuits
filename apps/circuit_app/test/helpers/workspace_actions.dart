import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared test helpers for interacting with the redesigned workspace shell.
Future<void> openWorkspaceDrawer(WidgetTester tester) async {
  await tester.tap(find.byTooltip('منو'));
  await tester.pumpAndSettle();
}

Future<void> _tapDrawerItem(WidgetTester tester, Finder finder) async {
  await openWorkspaceDrawer(tester);
  final inDrawer = find.descendant(of: find.byType(Drawer), matching: finder);
  await tester.ensureVisible(inDrawer);
  await tester.pumpAndSettle();
  await tester.tap(inDrawer);
  await tester.pumpAndSettle();
}

Future<void> selectSampleFromDrawer(WidgetTester tester, String title) {
  return _tapDrawerItem(tester, find.text(title));
}

Future<void> clearCircuitFromDrawer(WidgetTester tester) {
  return _tapDrawerItem(tester, find.text('پاک کردن مدار'));
}

Future<void> openJsonFromDrawer(WidgetTester tester) {
  return _tapDrawerItem(tester, find.text('ورود / خروج JSON'));
}

Future<void> openLibraryFromDrawer(WidgetTester tester) {
  return _tapDrawerItem(tester, find.text('مدارهای ذخیره‌شده'));
}

Future<void> openVisionScanFromDrawer(WidgetTester tester) {
  return _tapDrawerItem(tester, find.text('اسکن آزمایشی با دوربین (بتا)'));
}

Future<void> toggleReferenceArrowsFromDrawer(
  WidgetTester tester, {
  required bool currentlyShown,
}) {
  final label = currentlyShown
      ? 'مخفی کردن پیکان‌های مرجع'
      : 'نمایش پیکان‌های مرجع';
  return _tapDrawerItem(tester, find.text(label));
}

Future<void> toggleNodeBadgesFromDrawer(
  WidgetTester tester, {
  required bool currentlyShown,
}) {
  final label = currentlyShown
      ? 'مخفی کردن ولتاژ گره‌ها'
      : 'نمایش ولتاژ گره‌ها';
  return _tapDrawerItem(tester, find.text(label));
}

Future<void> toggleSmartProbeFromDrawer(WidgetTester tester) {
  return _tapDrawerItem(tester, find.text('پیش‌نمایش هوشمند'));
}

/// Cycles the narrow-layout results sheet via its drag handle (`collapsed -> half -> full`).
Future<void> expandResultsSheet(
  WidgetTester tester, {
  bool toFull = false,
}) async {
  final handle = find.byKey(const Key('results_sheet_handle'));
  await tester.tap(handle);
  await tester.pumpAndSettle();
  if (toFull) {
    await tester.tap(handle);
    await tester.pumpAndSettle();
  }
}
