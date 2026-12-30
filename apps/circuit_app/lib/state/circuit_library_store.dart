import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show MethodChannel;

/// Lightweight metadata entry shown in the saved-circuits library list.
class SavedCircuitEntry {
  const SavedCircuitEntry({
    required this.id,
    required this.name,
    required this.updatedAt,
    required this.partCount,
    required this.queryCount,
    this.isCorrupt = false,
    this.errorMessage,
  });

  const SavedCircuitEntry.corrupt({
    required this.id,
    required this.name,
    required this.updatedAt,
    this.errorMessage,
  })  : partCount = 0,
        queryCount = 0,
        isCorrupt = true;

  final String id;
  final String name;
  final DateTime updatedAt;
  final int partCount;
  final int queryCount;
  final bool isCorrupt;
  final String? errorMessage;
}

/// Full loaded circuit pairing metadata with the parsed v2 [Schematic].
class LoadedCircuit {
  const LoadedCircuit({
    required this.entry,
    required this.schematic,
  });

  final SavedCircuitEntry entry;
  final Schematic schematic;
}

/// Signature for writing staged temp content during atomic saves.
typedef TempFileWriter = Future<void> Function(File tempFile, String content);

/// Zero-dependency offline store persisting each saved circuit as an individual
/// v2 JSON file inside the platform app-data directory.
///
/// Storage roots:
/// - Android: `MethodChannel` returning `context.filesDir.absolutePath` + `/library`
/// - Windows: `%LOCALAPPDATA%\circuit_app\library` (fallback to temp dir)
/// - Linux/macOS: `$XDG_DATA_HOME/circuit_app/library` or
///   `$HOME/.local/share/circuit_app/library` (fallback to temp dir)
/// - Tests: pass an explicit [directory], or use [InMemoryCircuitLibraryStore]
class CircuitLibraryStore {
  CircuitLibraryStore({
    Directory? directory,
    this._directoryProvider,
    DateTime Function()? clock,
    @visibleForTesting this._tempFileWriter,
  })  : _explicitDirectory = directory,
        _clock = clock ?? _defaultClock;

  static const String storageChannelName =
      'io.github.fadedknight2007.circuitapp/storage';
  static const String entryFormat = 'circuit_library_entry';
  static const int entryFormatVersion = 1;
  static const int maxNameLength = 80;

  static final MethodChannel _storageChannel =
      MethodChannel(storageChannelName);
  static final math.Random _random = math.Random();
  static int _idCounter = 0;
  static int _tempCounter = 0;

  final Directory? _explicitDirectory;
  final Future<Directory> Function()? _directoryProvider;
  final DateTime Function() _clock;
  final TempFileWriter? _tempFileWriter;

  Directory? _resolvedDirectory;

  static DateTime _defaultClock() => DateTime.now().toUtc();

  /// Validates a user-provided circuit name for Persian inline errors.
  /// Returns `null` when valid.
  static String? validateName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'نام مدار نمی‌تواند خالی باشد.';
    }
    if (trimmed.length > maxNameLength) {
      return 'نام مدار نباید بیشتر از $maxNameLength نویسه باشد.';
    }
    return null;
  }

  /// Resolves the library directory path for desktop platforms using pure
  /// inputs so path selection can be unit-tested on any OS.
  static String resolveDefaultDirectoryPath({
    required String operatingSystem,
    required Map<String, String> environment,
    required String fallbackTempPath,
  }) {
    final sep = operatingSystem == 'windows' ? r'\' : '/';
    String joinParts(List<String> parts) {
      final cleaned = <String>[];
      for (var i = 0; i < parts.length; i++) {
        var part = parts[i];
        if (part.isEmpty) continue;
        if (i > 0) {
          part = part.replaceAll(RegExp(r'^[/\\]+'), '');
        }
        part = part.replaceAll(RegExp(r'[/\\]+$'), '');
        if (part.isNotEmpty) {
          cleaned.add(part);
        }
      }
      return cleaned.join(sep);
    }

    if (operatingSystem == 'windows') {
      final localAppData = environment['LOCALAPPDATA']?.trim() ?? '';
      if (localAppData.isNotEmpty) {
        return joinParts([localAppData, 'circuit_app', 'library']);
      }
      return joinParts([fallbackTempPath, 'circuit_app', 'library']);
    }

    final xdgDataHome = environment['XDG_DATA_HOME']?.trim() ?? '';
    if (xdgDataHome.isNotEmpty) {
      return joinParts([xdgDataHome, 'circuit_app', 'library']);
    }

    final home = environment['HOME']?.trim() ?? '';
    if (home.isNotEmpty) {
      return joinParts([home, '.local', 'share', 'circuit_app', 'library']);
    }

    return joinParts([fallbackTempPath, 'circuit_app', 'library']);
  }

  /// Resolves the platform-appropriate default library [Directory].
  static Future<Directory> resolveDefaultDirectory() async {
    if (Platform.isAndroid) {
      try {
        final filesDir =
            await _storageChannel.invokeMethod<String>('getFilesDir');
        if (filesDir != null && filesDir.trim().isNotEmpty) {
          return Directory('${filesDir.trim()}${Platform.pathSeparator}library');
        }
      } catch (_) {
        // Fall through to system temp directory if channel is unavailable.
      }
      return Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}circuit_app'
        '${Platform.pathSeparator}library',
      );
    }

    final path = resolveDefaultDirectoryPath(
      operatingSystem: Platform.operatingSystem,
      environment: Platform.environment,
      fallbackTempPath: Directory.systemTemp.path,
    );
    return Directory(path);
  }

  /// Returns the active storage directory (creating nothing yet).
  Future<Directory> resolveDirectory() async {
    final explicit = _explicitDirectory;
    if (explicit != null) return explicit;
    final cached = _resolvedDirectory;
    if (cached != null) return cached;
    final provider = _directoryProvider;
    final dir = provider != null ? await provider() : await resolveDefaultDirectory();
    _resolvedDirectory = dir;
    return dir;
  }

  String _generateId(DateTime nowUtc) {
    final ts = nowUtc.microsecondsSinceEpoch.toRadixString(36);
    final seq = (_idCounter++).toRadixString(36);
    final rand = _random.nextInt(0x7fffffff).toRadixString(36);
    return 'c_${ts}_${seq}_$rand';
  }

  void _validateSafeFileStem(String id) {
    if (id.isEmpty ||
        id == '.' ||
        id == '..' ||
        id.contains('/') ||
        id.contains(r'\') ||
        id.contains('\u0000')) {
      throw FormatException('شناسه فایل نامعتبر است: $id');
    }
  }

  File _fileForId(Directory dir, String id) {
    _validateSafeFileStem(id);
    return File('${dir.path}${Platform.pathSeparator}$id.json');
  }

  String _encodeEntry({
    required String id,
    required String name,
    required DateTime updatedAtUtc,
    required Schematic schematic,
  }) {
    final payload = <String, Object?>{
      'format': entryFormat,
      'formatVersion': entryFormatVersion,
      'id': id,
      'name': name,
      'updatedAt': updatedAtUtc.toIso8601String(),
      'partCount': schematic.parts.length,
      'queryCount': schematic.queries.length,
      'schematic': schematic.toJson(),
    };
    const encoder = JsonEncoder.withIndent('  ');
    return encoder.convert(payload);
  }

  LoadedCircuit _decodeEntry(String fileId, String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('ساختار ریشه فایل JSON معتبر نیست.');
    }

    final format = decoded['format'];
    if (format != entryFormat) {
      throw const FormatException('قالب فایل کتابخانه پشتیبانی نمی‌شود.');
    }

    final formatVersion = decoded['formatVersion'];
    if (formatVersion != entryFormatVersion) {
      throw FormatException('نسخه قالب فایل نامعتبر است: $formatVersion');
    }

    final rawName = decoded['name'];
    if (rawName is! String || rawName.trim().isEmpty) {
      throw const FormatException('نام مدار در فایل ذخیره شده معتبر نیست.');
    }
    final name = rawName.trim();

    final rawUpdatedAt = decoded['updatedAt'];
    if (rawUpdatedAt is! String) {
      throw const FormatException('زمان ویرایش در فایل معتبر نیست.');
    }
    final updatedAt = DateTime.parse(rawUpdatedAt).toUtc();

    final rawSchematic = decoded['schematic'];
    if (rawSchematic == null) {
      throw const FormatException('اطلاعات طرحواره مدار در فایل موجود نیست.');
    }
    final schematic = Schematic.fromJson(rawSchematic);

    final entry = SavedCircuitEntry(
      id: fileId,
      name: name,
      updatedAt: updatedAt,
      partCount: schematic.parts.length,
      queryCount: schematic.queries.length,
    );
    return LoadedCircuit(entry: entry, schematic: schematic);
  }

  SavedCircuitEntry _buildCorruptEntry(
    String fileId,
    String? raw,
    DateTime fallbackUpdatedAt,
    Object error,
  ) {
    String name = fileId;
    DateTime updatedAt = fallbackUpdatedAt.toUtc();
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, Object?>) {
          final maybeName = decoded['name'];
          if (maybeName is String && maybeName.trim().isNotEmpty) {
            name = maybeName.trim();
          }
          final maybeDate = decoded['updatedAt'];
          if (maybeDate is String) {
            final parsed = DateTime.tryParse(maybeDate);
            if (parsed != null) updatedAt = parsed.toUtc();
          }
        }
      } catch (_) {
        // Ignore secondary parse failures; fallback metadata is already set.
      }
    }
    return SavedCircuitEntry.corrupt(
      id: fileId,
      name: name,
      updatedAt: updatedAt,
      errorMessage: error is FormatException ? error.message : error.toString(),
    );
  }

  Future<void> _atomicWrite(Directory dir, File target, String content) async {
    await dir.create(recursive: true);
    final tempFile = File(
      '${target.path}.tmp.${_clock().microsecondsSinceEpoch}_${_tempCounter++}',
    );
    try {
      final writer = _tempFileWriter;
      if (writer != null) {
        await writer(tempFile, content);
      } else {
        await tempFile.writeAsString(content, encoding: utf8, flush: true);
      }
      await tempFile.rename(target.path);
    } catch (_) {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {
        // Best-effort temp cleanup.
      }
      rethrow;
    }
  }

  /// Lists all saved circuits (including corrupt entries) sorted by `updatedAt`
  /// descending.
  Future<List<SavedCircuitEntry>> list() async {
    final dir = await resolveDirectory();
    if (!await dir.exists()) {
      return const [];
    }

    final entries = <SavedCircuitEntry>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final fileName = entity.uri.pathSegments.last;
      if (!fileName.endsWith('.json') || fileName.contains('.json.tmp.')) {
        continue;
      }
      final fileId = fileName.substring(0, fileName.length - '.json'.length);
      DateTime fallbackDate = _clock().toUtc();
      String? raw;
      try {
        final stat = await entity.stat();
        fallbackDate = stat.modified.toUtc();
        raw = await entity.readAsString(encoding: utf8);
        entries.add(_decodeEntry(fileId, raw).entry);
      } catch (e) {
        entries.add(_buildCorruptEntry(fileId, raw, fallbackDate, e));
      }
    }

    entries.sort((a, b) {
      final byDate = b.updatedAt.compareTo(a.updatedAt);
      if (byDate != 0) return byDate;
      return a.name.compareTo(b.name);
    });
    return entries;
  }

  /// Saves a schematic to the library.
  ///
  /// When [id] is `null`, a new opaque file ID is generated. When [id] is
  /// provided, that existing entry is atomically overwritten in place.
  Future<SavedCircuitEntry> save({
    String? id,
    required String name,
    required Schematic schematic,
  }) async {
    final nameError = validateName(name);
    if (nameError != null) {
      throw FormatException(nameError);
    }
    final trimmedName = name.trim();
    final nowUtc = _clock().toUtc();
    final dir = await resolveDirectory();
    final resolvedId = id ?? _generateId(nowUtc);
    final file = _fileForId(dir, resolvedId);
    final encoded = _encodeEntry(
      id: resolvedId,
      name: trimmedName,
      updatedAtUtc: nowUtc,
      schematic: schematic,
    );
    await _atomicWrite(dir, file, encoded);
    return SavedCircuitEntry(
      id: resolvedId,
      name: trimmedName,
      updatedAt: nowUtc,
      partCount: schematic.parts.length,
      queryCount: schematic.queries.length,
    );
  }

  /// Loads a saved circuit and its parsed v2 [Schematic].
  Future<LoadedCircuit> load(String id) async {
    final dir = await resolveDirectory();
    final file = _fileForId(dir, id);
    if (!await file.exists()) {
      throw const FormatException('فایل مدار ذخیره شده یافت نشد.');
    }
    final raw = await file.readAsString(encoding: utf8);
    return _decodeEntry(id, raw);
  }

  /// Renames an existing valid saved circuit atomically.
  Future<SavedCircuitEntry> rename(String id, String newName) async {
    final nameError = validateName(newName);
    if (nameError != null) {
      throw FormatException(nameError);
    }
    final loaded = await load(id);
    return save(
      id: loaded.entry.id,
      name: newName.trim(),
      schematic: loaded.schematic,
    );
  }

  /// Creates a new copy of an existing valid saved circuit under a fresh ID.
  Future<SavedCircuitEntry> duplicate(String id, {String? newName}) async {
    final loaded = await load(id);
    final candidate = newName ?? _defaultDuplicateName(loaded.entry.name);
    return save(
      name: candidate,
      schematic: loaded.schematic,
    );
  }

  String _defaultDuplicateName(String baseName) {
    const suffix = ' (کپی)';
    final combined = '$baseName$suffix';
    if (combined.length <= maxNameLength) {
      return combined;
    }
    final allowed = maxNameLength - suffix.length;
    return '${baseName.substring(0, allowed).trimRight()}$suffix';
  }

  /// Deletes a saved circuit file (including corrupt entries).
  Future<void> delete(String id) async {
    final dir = await resolveDirectory();
    final file = _fileForId(dir, id);
    if (await file.exists()) {
      await file.delete();
    }
  }
}

/// Pure in-memory implementation of [CircuitLibraryStore] for fast,
/// deterministic widget tests running inside Flutter's fake async zone.
class InMemoryCircuitLibraryStore extends CircuitLibraryStore {
  InMemoryCircuitLibraryStore({
    super.clock,
  }) : _entries = {};

  final Map<String, _MemoryEntry> _entries;
  int _seq = 0;

  /// Adds a pre-seeded corrupt entry for testing corrupt-file resilience.
  void seedCorrupt({
    required String id,
    String? name,
    DateTime? updatedAt,
    String errorMessage = 'ساختار JSON معتبر نیست.',
  }) {
    _entries[id] = _MemoryEntry.corrupt(
      entry: SavedCircuitEntry.corrupt(
        id: id,
        name: name ?? id,
        updatedAt: (updatedAt ?? _clock()).toUtc(),
        errorMessage: errorMessage,
      ),
    );
  }

  /// Adds a pre-seeded valid entry for widget tests.
  SavedCircuitEntry seedValid({
    String? id,
    required String name,
    required Schematic schematic,
    DateTime? updatedAt,
  }) {
    final ts = (updatedAt ?? _clock()).toUtc();
    final resolvedId = id ?? 'mem_${_seq++}';
    final entry = SavedCircuitEntry(
      id: resolvedId,
      name: name.trim(),
      updatedAt: ts,
      partCount: schematic.parts.length,
      queryCount: schematic.queries.length,
    );
    _entries[resolvedId] = _MemoryEntry.valid(
      entry: entry,
      schematic: schematic,
    );
    return entry;
  }

  @override
  Future<List<SavedCircuitEntry>> list() async {
    final items = [for (final item in _entries.values) item.entry];
    items.sort((a, b) {
      final byDate = b.updatedAt.compareTo(a.updatedAt);
      if (byDate != 0) return byDate;
      return a.name.compareTo(b.name);
    });
    return items;
  }

  @override
  Future<SavedCircuitEntry> save({
    String? id,
    required String name,
    required Schematic schematic,
  }) async {
    final error = CircuitLibraryStore.validateName(name);
    if (error != null) throw FormatException(error);
    final trimmed = name.trim();
    final nowUtc = _clock().toUtc();
    final resolvedId = id ?? 'mem_${_seq++}';
    final entry = SavedCircuitEntry(
      id: resolvedId,
      name: trimmed,
      updatedAt: nowUtc,
      partCount: schematic.parts.length,
      queryCount: schematic.queries.length,
    );
    _entries[resolvedId] = _MemoryEntry.valid(
      entry: entry,
      schematic: schematic,
    );
    return entry;
  }

  @override
  Future<LoadedCircuit> load(String id) async {
    final item = _entries[id];
    if (item == null) {
      throw const FormatException('فایل مدار ذخیره شده یافت نشد.');
    }
    if (item.entry.isCorrupt || item.schematic == null) {
      throw FormatException(item.entry.errorMessage ?? 'فایل خراب است.');
    }
    return LoadedCircuit(entry: item.entry, schematic: item.schematic!);
  }

  @override
  Future<SavedCircuitEntry> rename(String id, String newName) async {
    final error = CircuitLibraryStore.validateName(newName);
    if (error != null) throw FormatException(error);
    final loaded = await load(id);
    return save(
      id: loaded.entry.id,
      name: newName.trim(),
      schematic: loaded.schematic,
    );
  }

  @override
  Future<SavedCircuitEntry> duplicate(String id, {String? newName}) async {
    final loaded = await load(id);
    return save(
      name: newName ?? _defaultDuplicateName(loaded.entry.name),
      schematic: loaded.schematic,
    );
  }

  @override
  Future<void> delete(String id) async {
    _entries.remove(id);
  }
}

class _MemoryEntry {
  const _MemoryEntry.valid({
    required this.entry,
    required Schematic this.schematic,
  });

  const _MemoryEntry.corrupt({required this.entry}) : schematic = null;

  final SavedCircuitEntry entry;
  final Schematic? schematic;
}
