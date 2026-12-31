import 'dart:convert';
import 'dart:io';

import 'package:circuit_app/main.dart';
import 'package:circuit_app/screens/vision_review_screen.dart';
import 'package:circuit_app/state/circuit_library_store.dart';
import 'package:circuit_app/utils/vision_warnings.dart';
import 'package:circuit_app/widgets/schematic_canvas.dart';
import 'package:circuit_app/widgets/vision_source_overlay.dart';
import 'package:circuit_core/circuit_core.dart' as core;
import 'package:circuit_vision/circuit_vision.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/services.dart' show AssetBundle, ByteData, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/workspace_actions.dart';

class _FixtureAssetBundle extends AssetBundle {
  _FixtureAssetBundle(this._fixtures);

  final Map<String, String> _fixtures;

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) {
    final value = _fixtures[key];
    if (value != null) {
      return SynchronousFuture<String>(value);
    }
    return rootBundle.loadString(key, cache: cache);
  }

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) => rootBundle.loadStructuredData(key, parser);
}

bool _containsPersian(String text) => RegExp(r'[\u0600-\u06FF]').hasMatch(text);

Widget _wrapWithApp(Widget child, AssetBundle bundle) {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0F4C81),
    brightness: Brightness.light,
  );
  return DefaultAssetBundle(
    bundle: bundle,
    child: MaterialApp(
      theme: ThemeData(useMaterial3: true, colorScheme: colorScheme),
      builder: (context, inner) => Directionality(
        textDirection: TextDirection.rtl,
        child: inner ?? const SizedBox.shrink(),
      ),
      home: child,
    ),
  );
}

void main() {
  late Map<String, String> fixtureContents;
  late AssetBundle fixtureBundle;

  setUpAll(() {
    fixtureContents = {
      for (final fixture in kVisionFixtures)
        fixture.assetPath: File(fixture.assetPath).readAsStringSync(),
    };
    fixtureBundle = _FixtureAssetBundle(fixtureContents);
  });
  group('Persian warning descriptions', () {
    test(
      'covers all 11 VisionWarningCode values with distinct Persian text',
      () {
        expect(VisionWarningCode.values.length, equals(11));

        final seenTitles = <String>{};
        for (final code in VisionWarningCode.values) {
          final warning = VisionWarning(
            code: code,
            partIds: const ['V1'],
            box: PixelBox(10, 20, 30, 40),
          );
          final title = visionWarningTitle(code);
          final desc = describeVisionWarning(warning);

          expect(title.trim(), isNotEmpty, reason: '$code missing title');
          expect(_containsPersian(title), isTrue, reason: '$code not Persian');
          expect(
            seenTitles.add(title),
            isTrue,
            reason: '$code duplicates title "$title"',
          );
          expect(desc.title, equals(title));
          expect(desc.message.trim(), isNotEmpty, reason: '$code missing msg');
          expect(_containsPersian(desc.message), isTrue);

          if (code == VisionWarningCode.danglingPin ||
              code == VisionWarningCode.polarityUnknown ||
              code == VisionWarningCode.controlKindUnknown) {
            expect(desc.message, contains('V1'));
          }
        }
      },
    );
  });

  group('Bundled VisionInput fixtures', () {
    test('all 5 JSON fixtures parse and emit expected warnings', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      expect(kVisionFixtures.length, equals(5));

      final expectedWarnings = <String, Set<VisionWarningCode>>{
        'clean': <VisionWarningCode>{},
        'polarity_unknown': {VisionWarningCode.polarityUnknown},
        'dependent_source': {VisionWarningCode.controlKindUnknown},
        'no_ground': {VisionWarningCode.noGround},
        'dangling_pin': {VisionWarningCode.danglingPin},
      };

      for (final fixture in kVisionFixtures) {
        final raw = await rootBundle.loadString(fixture.assetPath);
        final input = VisionInput.fromJson(jsonDecode(raw));
        final result = buildSchematic(input);
        final codes = result.warnings.map((w) => w.code).toSet();

        expect(
          codes,
          equals(expectedWarnings[fixture.id]),
          reason: 'Unexpected warnings for fixture ${fixture.id}',
        );
      }
    });

    testWidgets('all 5 fixtures open cleanly on a narrow mobile viewport', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrapWithApp(const VisionReviewScreen(), fixtureBundle),
      );
      await tester.pumpAndSettle();

      for (final fixture in kVisionFixtures) {
        final chip = find.widgetWithText(ChoiceChip, fixture.title);
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();

        expect(
          tester.takeException(),
          isNull,
          reason: 'Overflow on source overlay for ${fixture.id}',
        );

        // Switch to draft schematic canvas as well.
        await tester.tap(find.text('پیش‌نویس'));
        await tester.pumpAndSettle();
        expect(find.byType(SchematicCanvas), findsOneWidget);
        expect(
          tester.takeException(),
          isNull,
          reason: 'Overflow on draft canvas for ${fixture.id}',
        );

        // Switch back to source boxes overlay.
        await tester.tap(find.text('کادرها'));
        await tester.pumpAndSettle();
        expect(find.byType(VisionSourceOverlay), findsOneWidget);
      }
    });
  });

  group('Warning selection and in-place draft fixes', () {
    testWidgets('tapping warnings selects part or highlights warning box', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final unsupportedBox = PixelBox(420, 60, 500, 140);
      final input = VisionInput(
        width: 600,
        height: 400,
        components: [
          DetectedComponent(
            kind: DetectedComponentKind.voltageSource,
            box: PixelBox(80, 120, 140, 240),
            pins: [PixelPoint(110, 120), PixelPoint(110, 240)],
            score: 0.9,
            polarityKnown: false,
          ),
          DetectedComponent(
            kind: DetectedComponentKind.resistor,
            box: PixelBox(220, 60, 340, 100),
            pins: [PixelPoint(220, 80), PixelPoint(340, 80)],
            score: 0.95,
          ),
          DetectedComponent(
            kind: DetectedComponentKind.ground,
            box: PixelBox(90, 280, 130, 320),
            pins: [PixelPoint(110, 280)],
            score: 0.96,
          ),
          DetectedComponent(
            kind: DetectedComponentKind.unsupported,
            box: unsupportedBox,
            pins: [PixelPoint(420, 100), PixelPoint(500, 100)],
            score: 0.8,
          ),
        ],
        segments: [
          DetectedSegment(
            p1: PixelPoint(110, 120),
            p2: PixelPoint(110, 80),
            score: 0.95,
          ),
          DetectedSegment(
            p1: PixelPoint(110, 80),
            p2: PixelPoint(220, 80),
            score: 0.95,
          ),
          DetectedSegment(
            p1: PixelPoint(110, 240),
            p2: PixelPoint(110, 280),
            score: 0.95,
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapWithApp(VisionReviewScreen(initialInput: input), fixtureBundle),
      );
      await tester.pumpAndSettle();

      // Tap polarityUnknown warning -> selects V1.
      final polarityWarning = find.text('قطبیت منبع نامشخص است');
      await tester.ensureVisible(polarityWarning);
      await tester.tap(polarityWarning);
      await tester.pumpAndSettle();

      var overlay = tester.widget<VisionSourceOverlay>(
        find.byType(VisionSourceOverlay),
      );
      expect(overlay.selectedPartId, equals('V1'));
      expect(overlay.highlightedBox, equals(PixelBox(80, 120, 140, 240)));

      // Tap unsupported warning -> highlights warning's box with no part.
      final unsupportedWarning = find.text('المان پشتیبانی‌نشده');
      await tester.ensureVisible(unsupportedWarning);
      await tester.tap(unsupportedWarning);
      await tester.pumpAndSettle();

      overlay = tester.widget<VisionSourceOverlay>(
        find.byType(VisionSourceOverlay),
      );
      expect(overlay.selectedPartId, isNull);
      expect(overlay.highlightedBox, equals(unsupportedBox));
    });

    testWidgets(
      'flip & confirm polarity update draft without mutating VisionResult warnings',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _wrapWithApp(
            const VisionReviewScreen(initialFixtureId: 'polarity_unknown'),
            fixtureBundle,
          ),
        );
        await tester.pumpAndSettle();

        // Select V1 by tapping the polarity warning.
        await tester.tap(find.text('قطبیت منبع نامشخص است'));
        await tester.pumpAndSettle();

        final beforePins = tester
            .widget<SchematicCanvas>(find.byType(SchematicCanvas))
            .schematic
            .parts
            .firstWhere((p) => p.id == 'V1')
            .pins;

        // Flip polarity swaps pins [a, b] -> [b, a] without clearing polarityUnknown.
        await tester.tap(find.text('وارونه‌سازی قطبیت'));
        await tester.pumpAndSettle();

        final afterPins = tester
            .widget<SchematicCanvas>(find.byType(SchematicCanvas))
            .schematic
            .parts
            .firstWhere((p) => p.id == 'V1')
            .pins;
        expect(afterPins, equals([beforePins[1], beforePins[0]]));
        expect(find.text('قطبیت تاییدنشده:'), findsOneWidget);

        // Confirm polarity clears unresolved polarity from live draft checks.
        await tester.tap(find.text('تایید قطبیت'));
        await tester.pumpAndSettle();

        expect(find.text('قطبیت تاییدنشده:'), findsNothing);
        // Original VisionResult warning stays in the separate warnings card.
        expect(
          find.descendant(
            of: find.byKey(const Key('vision_result_warnings_card')),
            matching: find.text('قطبیت منبع نامشخص است'),
          ),
          findsOneWidget,
        );
        expect(find.text('برطرف شد'), findsOneWidget);
      },
    );

    testWidgets(
      'edit value & control kind (VCVS -> CCVS) updates live checks; cascade delete removes dependent',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _wrapWithApp(
            const VisionReviewScreen(initialFixtureId: 'dependent_source'),
            fixtureBundle,
          ),
        );
        await tester.pumpAndSettle();

        // E1 initially appears in missing controls card.
        final draftChecksCard = find.byKey(
          const Key('vision_draft_checks_card'),
        );
        expect(
          find.descendant(
            of: draftChecksCard,
            matching: find.text('کنترل‌های ناقص:'),
          ),
          findsOneWidget,
        );

        // Tap controlKindUnknown warning to select E1, then open inspector dialog.
        await tester.tap(find.text('نوع کنترل منبع وابسته نامشخص است'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ویرایش مقدار / کنترل'));
        await tester.pumpAndSettle();

        // Enter gain = 3 and switch from VCVS -> CCVS controlled by R1.
        await tester.enterText(find.byType(TextField).first, '3');
        final currBtn = find.text('کنترل جریان (I)');
        await tester.ensureVisible(currBtn);
        await tester.pumpAndSettle();
        await tester.tap(currBtn);
        await tester.pumpAndSettle();

        final currDropdown = find.byType(DropdownButtonFormField<String>);
        await tester.ensureVisible(currDropdown);
        await tester.pumpAndSettle();
        await tester.tap(currDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('R1').last);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'اعمال تغییرات'));
        await tester.pumpAndSettle();

        final e1 = tester
            .widget<SchematicCanvas>(find.byType(SchematicCanvas))
            .schematic
            .parts
            .firstWhere((p) => p.id == 'E1');
        expect(e1.type, equals(core.PartType.ccvs));
        expect(e1.value, equals(3.0));
        expect(e1.control?.current, equals('R1'));

        // Live draft checks recomputed immediately.
        expect(
          find.descendant(
            of: draftChecksCard,
            matching: find.textContaining('همه کنترل‌ها مشخص شده‌اند'),
          ),
          findsOneWidget,
        );

        // Now delete R1 (referenced by E1) -> cascade confirmation removes both.
        final r1Chip = find.descendant(
          of: draftChecksCard,
          matching: find.widgetWithText(ActionChip, 'R1'),
        );
        await tester.tap(r1Chip);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'انصراف'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(OutlinedButton, 'حذف'));
        await tester.pumpAndSettle();
        expect(find.text('تایید حذف المان وابسته‌دار'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'حذف موارد مرتبط'));
        await tester.pumpAndSettle();

        final idsAfterDelete = tester
            .widget<SchematicCanvas>(find.byType(SchematicCanvas))
            .schematic
            .parts
            .map((p) => p.id)
            .toSet();
        expect(idsAfterDelete.contains('R1'), isFalse);
        expect(idsAfterDelete.contains('E1'), isFalse);
      },
    );

    testWidgets('add ground updates live draft ground status', (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrapWithApp(
          const VisionReviewScreen(initialFixtureId: 'no_ground'),
          fixtureBundle,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('وضعیت زمین (GND): ندارد'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'افزودن زمین'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'افزودن'));
      await tester.pumpAndSettle();

      expect(find.text('وضعیت زمین (GND): موجود'), findsOneWidget);
      final hasGnd = tester
          .widget<SchematicCanvas>(find.byType(SchematicCanvas))
          .schematic
          .parts
          .any((p) => p.type == core.PartType.gnd);
      expect(hasGnd, isTrue);
    });
  });

  group('Workspace integration: apply, single undo, cancel, mobile entry', () {
    testWidgets(
      'cancel leaves editor unchanged; apply replaces in one undo step',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          DefaultAssetBundle(
            bundle: fixtureBundle,
            child: CircuitApp(libraryStore: InMemoryCircuitLibraryStore()),
          ),
        );
        await tester.pumpAndSettle();

        final originalSchematic = tester
            .widget<SchematicCanvas>(find.byType(SchematicCanvas))
            .schematic;

        // Open Vision Review via experimental chooser in drawer and cancel -> no mutation.
        await openVisionScanFromDrawer(tester);
        await tester.tap(find.text('بازبینی بینایی (V2a)'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'بدون زمین'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(OutlinedButton, 'انصراف'));
        await tester.pumpAndSettle();

        final afterCancel = tester
            .widget<SchematicCanvas>(find.byType(SchematicCanvas))
            .schematic;
        expect(afterCancel, equals(originalSchematic));

        // Open Vision Review again, switch to no_ground (unresolved items), apply.
        await openVisionScanFromDrawer(tester);
        await tester.tap(find.text('بازبینی بینایی (V2a)'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'بدون زمین'));
        await tester.pumpAndSettle();

        // Capture draft schematic before applying.
        final draftToApply = tester
            .widget<SchematicCanvas>(
              find.descendant(
                of: find.byType(VisionReviewScreen),
                matching: find.byType(SchematicCanvas),
              ),
            )
            .schematic;

        await tester.tap(find.widgetWithText(FilledButton, 'اعمال به مدار'));
        await tester.pumpAndSettle();

        // Confirmation dialog mentions unresolved items and allows cancel.
        expect(find.text('تایید اعمال به مدار'), findsOneWidget);
        expect(
          find.textContaining('موارد حل‌نشده در پیش‌نویس'),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(TextButton, 'انصراف'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(VisionReviewScreen), findsOneWidget);

        // Apply for real.
        await tester.tap(find.widgetWithText(FilledButton, 'اعمال به مدار'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'اعمال'));
        await tester.pumpAndSettle();

        expect(find.byType(VisionReviewScreen), findsNothing);
        final afterApply = tester
            .widget<SchematicCanvas>(find.byType(SchematicCanvas))
            .schematic;
        expect(afterApply, equals(draftToApply));

        // One undo step restores the exact original schematic.
        await tester.tap(find.byTooltip('واگرد (Undo)'));
        await tester.pumpAndSettle();

        final afterUndo = tester
            .widget<SchematicCanvas>(find.byType(SchematicCanvas))
            .schematic;
        expect(afterUndo, equals(originalSchematic));
      },
    );

    testWidgets('mobile overflow menu opens Vision Review cleanly', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: fixtureBundle,
          child: CircuitApp(libraryStore: InMemoryCircuitLibraryStore()),
        ),
      );
      await tester.pumpAndSettle();

      await openVisionScanFromDrawer(tester);
      await tester.tap(find.text('بازبینی بینایی (V2a)'));
      await tester.pumpAndSettle();

      expect(find.byType(VisionReviewScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('debug JSON import loads from pasted text and local file path', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final customJson = jsonEncode(
        VisionInput(
          width: 500,
          height: 300,
          components: [
            DetectedComponent(
              kind: DetectedComponentKind.resistor,
              box: PixelBox(100, 100, 220, 140),
              pins: [PixelPoint(100, 120), PixelPoint(220, 120)],
              score: 0.9,
            ),
          ],
        ).toJson(),
      );

      final tempFile = await tester.runAsync(() async {
        final file = File(
          '${Directory.systemTemp.path}/vision_test_input_${DateTime.now().microsecondsSinceEpoch}.json',
        );
        await file.writeAsString(customJson);
        return file;
      });
      addTearDown(() async {
        if (tempFile != null && tempFile.existsSync()) {
          tempFile.deleteSync();
        }
      });

      await tester.pumpWidget(
        _wrapWithApp(const VisionReviewScreen(), fixtureBundle),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('ورود JSON (دیباگ)'));
      await tester.pumpAndSettle();

      // Invalid version shows Persian error inline.
      await tester.enterText(
        find.byType(TextField).last,
        '{"version": 2, "width": 100, "height": 100}',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'بارگذاری'));
      await tester.pumpAndSettle();
      expect(find.textContaining('نامعتبر'), findsOneWidget);

      // Load valid JSON from temp file path and wait for async file read.
      await tester.enterText(find.byType(TextField).first, tempFile!.path);
      await tester.tap(find.widgetWithText(OutlinedButton, 'خواندن'));
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
        final jsonField = tester.widget<TextField>(find.byType(TextField).last);
        if (jsonField.controller!.text.contains('"resistor"')) {
          break;
        }
      }
      await tester.tap(find.widgetWithText(FilledButton, 'بارگذاری'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      final draft = tester
          .widget<SchematicCanvas>(find.byType(SchematicCanvas))
          .schematic;
      expect(draft.parts.map((p) => p.id), equals(['R1']));
      expect(find.text('وضعیت زمین (GND): ندارد'), findsOneWidget);

      // Also verify pasted valid JSON directly updates draft.
      final pastedJson = jsonEncode(
        VisionInput(
          width: 500,
          height: 300,
          components: [
            DetectedComponent(
              kind: DetectedComponentKind.voltageSource,
              box: PixelBox(100, 80, 160, 200),
              pins: [PixelPoint(130, 80), PixelPoint(130, 200)],
              score: 0.92,
            ),
            DetectedComponent(
              kind: DetectedComponentKind.ground,
              box: PixelBox(110, 200, 150, 240),
              pins: [PixelPoint(130, 200)],
              score: 0.95,
            ),
          ],
        ).toJson(),
      );
      await tester.tap(find.byTooltip('ورود JSON (دیباگ)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, pastedJson);
      await tester.tap(find.widgetWithText(FilledButton, 'بارگذاری'));
      await tester.pumpAndSettle();

      final pastedDraft = tester
          .widget<SchematicCanvas>(find.byType(SchematicCanvas))
          .schematic;
      expect(pastedDraft.parts.map((p) => p.id), equals(['V1', 'GND1']));
      expect(find.text('وضعیت زمین (GND): موجود'), findsOneWidget);
    });
  });
}
