import 'dart:convert';
import 'dart:io';

import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/state/circuit_library_store.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tempDir;
  late DateTime fakeNow;
  late CircuitLibraryStore store;

  DateTime nextTime() {
    final current = fakeNow;
    fakeNow = fakeNow.add(const Duration(minutes: 1));
    return current;
  }

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('circuit_library_test_');
    fakeNow = DateTime.utc(2026, 12, 30, 10, 0, 0);
    store = CircuitLibraryStore(directory: tempDir, clock: nextTime);
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('CircuitLibraryStore CRUD & metadata', () {
    test('returns empty list when library directory does not exist yet', () async {
      final missingDir = Directory('${tempDir.path}${Platform.pathSeparator}new_dir');
      final missingStore = CircuitLibraryStore(directory: missingDir, clock: nextTime);
      expect(await missingStore.list(), isEmpty);
      expect(await missingDir.exists(), isFalse);
    });

    test('save, list (sorted desc), load, update in place, rename, duplicate, delete',
        () async {
      final divider = sampleCircuits[0].schematic;
      final thevenin = sampleCircuits
          .firstWhere((p) => p.id == 'thevenin_divider')
          .schematic;

      final first = await store.save(name: 'تقسیم‌کننده', schematic: divider);
      final second = await store.save(name: 'مدار تونن', schematic: thevenin);

      expect(first.id, isNot(equals(second.id)));
      expect(first.partCount, equals(divider.parts.length));
      expect(first.queryCount, equals(divider.queries.length));
      expect(second.partCount, equals(thevenin.parts.length));
      expect(second.queryCount, equals(thevenin.queries.length));

      // Sorted by updatedAt descending (second saved later -> appears first).
      var items = await store.list();
      expect(items.map((e) => e.id).toList(), equals([second.id, first.id]));

      // Load verifies schematic equality.
      final loaded = await store.load(first.id);
      expect(loaded.entry.name, equals('تقسیم‌کننده'));
      expect(loaded.schematic, equals(divider));

      // Update first in place -> bumps updatedAt so it moves to the top.
      final updated = await store.save(
        id: first.id,
        name: 'تقسیم‌کننده',
        schematic: thevenin,
      );
      expect(updated.id, equals(first.id));
      expect(updated.partCount, equals(thevenin.parts.length));
      expect(updated.updatedAt.isAfter(second.updatedAt), isTrue);

      items = await store.list();
      expect(items.map((e) => e.id).toList(), equals([first.id, second.id]));

      // Rename second in place.
      final renamed = await store.rename(second.id, 'تونن ویرایش‌شده');
      expect(renamed.id, equals(second.id));
      expect(renamed.name, equals('تونن ویرایش‌شده'));
      expect((await store.load(second.id)).entry.name, equals('تونن ویرایش‌شده'));

      // Duplicate creates a new opaque ID with copied schematic.
      final copy = await store.duplicate(second.id);
      expect(copy.id, isNot(equals(second.id)));
      expect(copy.name, equals('تونن ویرایش‌شده (کپی)'));
      expect((await store.load(copy.id)).schematic, equals(thevenin));

      // Delete removes only the targeted file.
      await store.delete(first.id);
      items = await store.list();
      expect(items.map((e) => e.id).toSet(), equals({second.id, copy.id}));
    });

    test('UTF-8 Persian names with unsafe path chars use opaque ASCII filenames',
        () async {
      const trickyName = 'مدار تقویت‌کننده / فاز ۱: ورودی*خروجی؟ (آزمایش)';
      final schematic = sampleCircuits[0].schematic;

      final saved = await store.save(name: trickyName, schematic: schematic);
      expect(saved.name, equals(trickyName));
      expect(saved.id, matches(RegExp(r'^[a-zA-Z0-9_-]+$')));

      final files = tempDir.listSync().whereType<File>().toList();
      expect(files, hasLength(1));
      final fileName = files.single.uri.pathSegments.last;
      expect(fileName, equals('${saved.id}.json'));
      expect(fileName, matches(RegExp(r'^[a-zA-Z0-9_-]+\.json$')));

      final loaded = await store.load(saved.id);
      expect(loaded.entry.name, equals(trickyName));
      expect(loaded.schematic, equals(schematic));
    });

    test('rejects empty, whitespace-only, and overlong names', () async {
      expect(CircuitLibraryStore.validateName(''), isNotNull);
      expect(CircuitLibraryStore.validateName('   \t\n  '), isNotNull);
      expect(
        CircuitLibraryStore.validateName('آ' * (CircuitLibraryStore.maxNameLength + 1)),
        isNotNull,
      );
      expect(CircuitLibraryStore.validateName('مدار ساده'), isNull);

      await expectLater(
        store.save(name: '   ', schematic: sampleCircuits[0].schematic),
        throwsA(isA<FormatException>()),
      );

      final saved = await store.save(
        name: 'معتبر',
        schematic: sampleCircuits[0].schematic,
      );
      await expectLater(
        store.rename(saved.id, '   '),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('v2 Schematic round-trip', () {
    test('preserves value: null, control: null, and all query types', () async {
      final schematic = Schematic(
        version: 2,
        parts: [
          SchematicPart(
            id: 'V1',
            type: PartType.v,
            pins: const [GridPoint(0, 2), GridPoint(0, 0)],
            value: null,
          ),
          SchematicPart(
            id: 'R1',
            type: PartType.r,
            pins: const [GridPoint(0, 0), GridPoint(4, 0)],
            value: 1000,
          ),
          SchematicPart(
            id: 'E1',
            type: PartType.vcvs,
            pins: const [GridPoint(4, 0), GridPoint(4, 2)],
            value: 2.5,
            control: null,
          ),
          SchematicPart(
            id: 'H1',
            type: PartType.ccvs,
            pins: const [GridPoint(6, 0), GridPoint(6, 2)],
            value: null,
            control: null,
          ),
          SchematicPart(
            id: 'G1',
            type: PartType.gnd,
            pins: const [GridPoint(0, 2)],
          ),
        ],
        wires: const [
          [GridPoint(4, 2), GridPoint(0, 2)],
        ],
        queries: [
          SchematicVoltageQuery([
            PinRef(part: 'R1', pin: 'a'),
            PinRef(part: 'G1', pin: 'g'),
          ]),
          SchematicCurrentQuery('R1'),
          SchematicPowerQuery('R1'),
          SchematicTheveninQuery(
            [
              PinRef(part: 'R1', pin: 'b'),
              PinRef(part: 'G1', pin: 'g'),
            ],
            exclude: const ['E1'],
          ),
          SchematicNortonQuery(
            [
              PinRef(part: 'R1', pin: 'b'),
              PinRef(part: 'G1', pin: 'g'),
            ],
            exclude: const ['E1'],
          ),
        ],
      );

      final saved = await store.save(name: 'مدار ناقص با پرسش', schematic: schematic);
      expect(saved.partCount, equals(5));
      expect(saved.queryCount, equals(5));

      final loaded = await store.load(saved.id);
      expect(loaded.schematic, equals(schematic));
      expect(loaded.schematic.missingValueIds, equals(['V1', 'H1']));
      expect(loaded.schematic.missingControlIds, equals(['E1', 'H1']));
      expect(loaded.schematic.queries, equals(schematic.queries));

      // Verify raw JSON on disk is v2.
      final rawFile = File('${tempDir.path}${Platform.pathSeparator}${saved.id}.json');
      final decoded = jsonDecode(await rawFile.readAsString(encoding: utf8))
          as Map<String, Object?>;
      final rawSchematic = decoded['schematic'] as Map<String, Object?>;
      expect(rawSchematic['version'], equals(2));
    });
  });

  group('Atomic writes & corrupt file resilience', () {
    test('leaves no temp files behind and keeps prior save intact on write failure',
        () async {
      final originalSchematic = sampleCircuits[0].schematic;
      final updatedSchematic = sampleCircuits[1].schematic;

      final saved = await store.save(name: 'اولیه', schematic: originalSchematic);
      expect(
        tempDir
            .listSync()
            .where((e) => e.path.contains('.tmp.'))
            .toList(),
        isEmpty,
      );

      // Simulate a crash/write error halfway through writing the temp file.
      final failingStore = CircuitLibraryStore(
        directory: tempDir,
        clock: nextTime,
        tempFileWriter: (tempFile, content) async {
          await tempFile.writeAsString('{"partial": ', flush: true);
          throw const FileSystemException('Simulated disk full');
        },
      );

      await expectLater(
        failingStore.save(
          id: saved.id,
          name: 'به‌روزرسانی خراب',
          schematic: updatedSchematic,
        ),
        throwsA(isA<FileSystemException>()),
      );

      // Temp file was cleaned up and prior valid circuit is completely intact.
      expect(
        tempDir
            .listSync()
            .where((e) => e.path.contains('.tmp.'))
            .toList(),
        isEmpty,
      );
      final reloaded = await store.load(saved.id);
      expect(reloaded.entry.name, equals('اولیه'));
      expect(reloaded.schematic, equals(originalSchematic));
    });

    test('lists corrupt JSON files with warning metadata and allows deleting them',
        () async {
      final valid = await store.save(
        name: 'مدار سالم',
        schematic: sampleCircuits[0].schematic,
      );

      // 1. Completely broken JSON syntax.
      final brokenSyntax =
          File('${tempDir.path}${Platform.pathSeparator}broken.syntax.json');
      await brokenSyntax.writeAsString('{invalid json!!!', encoding: utf8);

      // 2. Valid JSON but unsupported format version with recoverable name.
      final badFormat =
          File('${tempDir.path}${Platform.pathSeparator}bad_format.json');
      await badFormat.writeAsString(
        jsonEncode({
          'format': 'other_format',
          'formatVersion': 99,
          'name': 'فایل ناسازگار',
          'updatedAt': '2026-12-30T09:00:00.000Z',
        }),
        encoding: utf8,
      );

      // 3. Valid wrapper but invalid schematic payload.
      final badSchematic =
          File('${tempDir.path}${Platform.pathSeparator}bad_schematic.json');
      await badSchematic.writeAsString(
        jsonEncode({
          'format': CircuitLibraryStore.entryFormat,
          'formatVersion': CircuitLibraryStore.entryFormatVersion,
          'name': 'طرحواره خراب',
          'updatedAt': '2026-12-30T08:00:00.000Z',
          'schematic': {'version': 2, 'parts': 'not-a-list', 'wires': []},
        }),
        encoding: utf8,
      );

      // 4. Leftover temp file should be ignored completely.
      final strayTmp =
          File('${tempDir.path}${Platform.pathSeparator}${valid.id}.json.tmp.123');
      await strayTmp.writeAsString('partial', encoding: utf8);

      final items = await store.list();
      expect(items, hasLength(4));

      final validEntry = items.firstWhere((e) => e.id == valid.id);
      expect(validEntry.isCorrupt, isFalse);

      final syntaxEntry = items.firstWhere((e) => e.id == 'broken.syntax');
      expect(syntaxEntry.isCorrupt, isTrue);
      expect(syntaxEntry.errorMessage, isNotEmpty);

      final formatEntry = items.firstWhere((e) => e.id == 'bad_format');
      expect(formatEntry.isCorrupt, isTrue);
      expect(formatEntry.name, equals('فایل ناسازگار'));

      final schematicEntry = items.firstWhere((e) => e.id == 'bad_schematic');
      expect(schematicEntry.isCorrupt, isTrue);
      expect(schematicEntry.name, equals('طرحواره خراب'));

      // Deleting corrupt files works without crashing.
      await store.delete('broken.syntax');
      await store.delete('bad_format');
      await store.delete('bad_schematic');
      final afterDelete = await store.list();
      expect(afterDelete.map((e) => e.id).toList(), equals([valid.id]));
    });
  });

  group('resolveDefaultDirectoryPath', () {
    test('uses LOCALAPPDATA on Windows with temp fallback', () {
      expect(
        CircuitLibraryStore.resolveDefaultDirectoryPath(
          operatingSystem: 'windows',
          environment: {'LOCALAPPDATA': r'C:\Users\Ali\AppData\Local'},
          fallbackTempPath: r'C:\Temp',
        ),
        equals(r'C:\Users\Ali\AppData\Local\circuit_app\library'),
      );
      expect(
        CircuitLibraryStore.resolveDefaultDirectoryPath(
          operatingSystem: 'windows',
          environment: {},
          fallbackTempPath: r'C:\Temp',
        ),
        equals(r'C:\Temp\circuit_app\library'),
      );
    });

    test('uses XDG_DATA_HOME then HOME then temp on Linux/macOS', () {
      expect(
        CircuitLibraryStore.resolveDefaultDirectoryPath(
          operatingSystem: 'linux',
          environment: {
            'XDG_DATA_HOME': '/custom/data',
            'HOME': '/home/ali',
          },
          fallbackTempPath: '/tmp',
        ),
        equals('/custom/data/circuit_app/library'),
      );
      expect(
        CircuitLibraryStore.resolveDefaultDirectoryPath(
          operatingSystem: 'linux',
          environment: {'HOME': '/home/ali'},
          fallbackTempPath: '/tmp',
        ),
        equals('/home/ali/.local/share/circuit_app/library'),
      );
      expect(
        CircuitLibraryStore.resolveDefaultDirectoryPath(
          operatingSystem: 'macos',
          environment: {},
          fallbackTempPath: '/var/tmp',
        ),
        equals('/var/tmp/circuit_app/library'),
      );
    });
  });
}
