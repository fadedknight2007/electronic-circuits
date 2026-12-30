const int supportedVersion = 2;
const Set<int> acceptedInputVersions = {1, 2};
const String reservedIdPrefix = '__';

Map<String, Object?> requireMap(Object? value, String field) {
  if (value is! Map) {
    throw FormatException('Field "$field" must be a JSON object.');
  }
  final result = <String, Object?>{};
  for (final entry in value.entries) {
    final key = entry.key;
    if (key is! String) {
      throw FormatException('Field "$field" must have string keys.');
    }
    result[key] = entry.value;
  }
  return result;
}

Object? requireField(Map<String, Object?> json, String field) {
  if (!json.containsKey(field)) {
    throw FormatException('Missing required field "$field".');
  }
  return json[field];
}

String requireNonEmptyString(Object? value, String field) {
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Field "$field" must be a non-empty string.');
  }
  return value;
}

String validateId(String value, String field) {
  final id = requireNonEmptyString(value, field);
  if (id.startsWith(reservedIdPrefix)) {
    throw FormatException(
      'Field "$field" must not start with reserved prefix "$reservedIdPrefix".',
    );
  }
  return id;
}

String requireValidId(Object? value, String field) =>
    validateId(requireNonEmptyString(value, field), field);

int requireExactInt(Object? value, String field) {
  if (value is! int) {
    throw FormatException('Field "$field" must be an integer.');
  }
  return value;
}

int validateVersion(int version) {
  if (version != supportedVersion) {
    throw FormatException(
      'Unsupported "version": $version (expected $supportedVersion).',
    );
  }
  return version;
}

int requireInputVersion(Object? value) {
  final version = requireExactInt(value, 'version');
  if (!acceptedInputVersions.contains(version)) {
    throw FormatException(
      'Unsupported "version": $version (expected 1 or 2).',
    );
  }
  return version;
}

int requireVersion(Object? value) =>
    validateVersion(requireExactInt(value, 'version'));

double validateFiniteDouble(double value, String field) {
  if (!value.isFinite) {
    throw FormatException('Field "$field" must be a finite number.');
  }
  return value == 0.0 ? 0.0 : value;
}

double requireFiniteDouble(Object? value, String field) {
  if (value is! num) {
    throw FormatException('Field "$field" must be a finite number.');
  }
  return validateFiniteDouble(value.toDouble(), field);
}

List<Object?> requireList(Object? value, String field) {
  if (value is! List) {
    throw FormatException('Field "$field" must be a list.');
  }
  return List<Object?>.from(value);
}

Map<String, double> validateFiniteDoubleMap(
  Map<String, double> map,
  String field,
) {
  final result = <String, double>{};
  for (final entry in map.entries) {
    if (entry.key.trim().isEmpty) {
      throw FormatException('Field "$field" must have non-empty string keys.');
    }
    result[entry.key] = validateFiniteDouble(
      entry.value,
      '$field.${entry.key}',
    );
  }
  return result;
}

Map<String, double> requireFiniteDoubleMap(Object? value, String field) {
  final raw = requireMap(value, field);
  final result = <String, double>{};
  for (final entry in raw.entries) {
    if (entry.key.trim().isEmpty) {
      throw FormatException('Field "$field" must have non-empty string keys.');
    }
    result[entry.key] = requireFiniteDouble(entry.value, '$field.${entry.key}');
  }
  return result;
}

bool listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) {
    return true;
  }
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

bool mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) {
    return true;
  }
  if (a.length != b.length) {
    return false;
  }
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}
