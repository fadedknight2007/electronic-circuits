import 'dart:math' as math;

const int supportedVersion = 2;
const int acVersion = 3;
const Set<int> acceptedInputVersions = {1, 2, 3};
const String reservedIdPrefix = '__';

int effectiveVersion({required bool hasAc}) => hasAc ? acVersion : supportedVersion;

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
  if (version != supportedVersion && version != acVersion) {
    throw FormatException(
      'Unsupported "version": $version (expected $supportedVersion or $acVersion).',
    );
  }
  return version;
}

int requireInputVersion(Object? value) {
  final version = requireExactInt(value, 'version');
  if (!acceptedInputVersions.contains(version)) {
    throw FormatException(
      'Unsupported "version": $version (expected 1, 2, or 3).',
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

enum AcFrequencyUnit {
  hz('Hz'),
  radPerSec('rad/s');

  const AcFrequencyUnit(this.jsonName);

  final String jsonName;

  static AcFrequencyUnit fromJson(Object? value) {
    if (value is String) {
      for (final unit in AcFrequencyUnit.values) {
        if (unit.jsonName == value) {
          return unit;
        }
      }
    }
    throw FormatException(
      'Unknown "acFrequency.unit": $value (expected "Hz" or "rad/s").',
    );
  }

  String toJson() => jsonName;
}

class AcFrequency {
  AcFrequency({
    required double value,
    required this.unit,
  }) : value = _validatePositiveFinite(value, 'acFrequency.value');

  factory AcFrequency.fromJson(Object? json) {
    final map = requireMap(json, 'acFrequency');
    final value = requireFiniteDouble(
      requireField(map, 'value'),
      'acFrequency.value',
    );
    final unit = AcFrequencyUnit.fromJson(requireField(map, 'unit'));
    return AcFrequency(value: value, unit: unit);
  }

  final double value;
  final AcFrequencyUnit unit;

  double get omega =>
      unit == AcFrequencyUnit.hz ? 2.0 * math.pi * value : value;

  static double _validatePositiveFinite(double value, String field) {
    final finite = validateFiniteDouble(value, field);
    if (finite <= 0.0) {
      throw FormatException('Field "$field" must be > 0.');
    }
    return finite;
  }

  Map<String, Object?> toJson() => {
        'value': value,
        'unit': unit.toJson(),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AcFrequency && other.value == value && other.unit == unit);

  @override
  int get hashCode => Object.hash(value, unit);

  @override
  String toString() => 'AcFrequency(value: $value, unit: ${unit.jsonName})';
}

class AcSource {
  AcSource({
    required double amplitude,
    required double phaseDeg,
  })  : amplitude = _validateNonNegativeFinite(amplitude, 'ac.amplitude'),
        phaseDeg = validateFiniteDouble(phaseDeg, 'ac.phaseDeg');

  factory AcSource.fromJson(Object? json) {
    final map = requireMap(json, 'ac');
    final amplitude = requireFiniteDouble(
      requireField(map, 'amplitude'),
      'ac.amplitude',
    );
    final phaseDeg = requireFiniteDouble(
      requireField(map, 'phaseDeg'),
      'ac.phaseDeg',
    );
    return AcSource(amplitude: amplitude, phaseDeg: phaseDeg);
  }

  /// Peak amplitude (cosine reference), `>= 0`.
  final double amplitude;

  /// Phase in degrees (cosine reference).
  final double phaseDeg;

  static double _validateNonNegativeFinite(double value, String field) {
    final finite = validateFiniteDouble(value, field);
    if (finite < 0.0) {
      throw FormatException('Field "$field" must be >= 0.');
    }
    return finite;
  }

  Map<String, Object?> toJson() => {
        'amplitude': amplitude,
        'phaseDeg': phaseDeg,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AcSource &&
          other.amplitude == amplitude &&
          other.phaseDeg == phaseDeg);

  @override
  int get hashCode => Object.hash(amplitude, phaseDeg);

  @override
  String toString() => 'AcSource(amplitude: $amplitude, phaseDeg: $phaseDeg)';
}
