import 'json_helpers.dart';
import 'schematic.dart';

enum QueryKind {
  voltage('voltage'),
  current('current'),
  power('power'),
  thevenin('thevenin'),
  norton('norton');

  const QueryKind(this.jsonName);

  final String jsonName;

  static QueryKind fromJson(Object? value, {String field = 'queries.kind'}) {
    if (value is String) {
      for (final kind in QueryKind.values) {
        if (kind.jsonName == value) {
          return kind;
        }
      }
    }
    throw FormatException('Unknown query "kind": $value (field "$field").');
  }

  String toJson() => jsonName;
}

List<T> _validatePair<T>(List<T> items, String field) {
  if (items.length != 2) {
    throw FormatException('Field "$field" must have exactly 2 entries.');
  }
  return List<T>.unmodifiable(items);
}

List<String> _validateExclude(List<String> exclude, String field) =>
    List<String>.unmodifiable(
      exclude.map((id) => validateId(id, field)),
    );

List<String> _parseExclude(Map<String, Object?> map, String field) {
  if (!map.containsKey('exclude')) {
    return const [];
  }
  final raw = requireList(map['exclude'], field);
  return raw.map((item) => requireValidId(item, field)).toList();
}

sealed class SchematicQuery {
  const SchematicQuery();

  factory SchematicQuery.fromJson(
    Object? json, {
    String field = 'queries',
  }) {
    final map = requireMap(json, field);
    final kind = QueryKind.fromJson(
      requireField(map, 'kind'),
      field: '$field.kind',
    );
    switch (kind) {
      case QueryKind.voltage:
        final betweenField = '$field.between';
        final raw = requireList(requireField(map, 'between'), betweenField);
        if (raw.length != 2) {
          throw FormatException(
            'Field "$betweenField" must have exactly 2 entries.',
          );
        }
        return SchematicVoltageQuery([
          PinRef.fromJson(raw[0], field: betweenField),
          PinRef.fromJson(raw[1], field: betweenField),
        ]);
      case QueryKind.current:
        return SchematicCurrentQuery(
          requireValidId(requireField(map, 'element'), '$field.element'),
        );
      case QueryKind.power:
        return SchematicPowerQuery(
          requireValidId(requireField(map, 'element'), '$field.element'),
        );
      case QueryKind.thevenin:
        final portField = '$field.port';
        final raw = requireList(requireField(map, 'port'), portField);
        if (raw.length != 2) {
          throw FormatException(
            'Field "$portField" must have exactly 2 entries.',
          );
        }
        return SchematicTheveninQuery(
          [
            PinRef.fromJson(raw[0], field: portField),
            PinRef.fromJson(raw[1], field: portField),
          ],
          exclude: _parseExclude(map, '$field.exclude'),
        );
      case QueryKind.norton:
        final portField = '$field.port';
        final raw = requireList(requireField(map, 'port'), portField);
        if (raw.length != 2) {
          throw FormatException(
            'Field "$portField" must have exactly 2 entries.',
          );
        }
        return SchematicNortonQuery(
          [
            PinRef.fromJson(raw[0], field: portField),
            PinRef.fromJson(raw[1], field: portField),
          ],
          exclude: _parseExclude(map, '$field.exclude'),
        );
    }
  }

  QueryKind get kind;
  Map<String, Object?> toJson();
}

final class SchematicVoltageQuery extends SchematicQuery {
  SchematicVoltageQuery(List<PinRef> between)
      : between = _validatePair(between, 'queries.between');

  final List<PinRef> between;

  @override
  QueryKind get kind => QueryKind.voltage;

  @override
  Map<String, Object?> toJson() => {
        'kind': kind.toJson(),
        'between': between.map((ref) => ref.toJson()).toList(),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SchematicVoltageQuery && listEquals(other.between, between));

  @override
  int get hashCode => Object.hash(kind, Object.hashAll(between));

  @override
  String toString() => 'SchematicVoltageQuery(between: $between)';
}

final class SchematicCurrentQuery extends SchematicQuery {
  SchematicCurrentQuery(String element)
      : element = validateId(element, 'queries.element');

  final String element;

  @override
  QueryKind get kind => QueryKind.current;

  @override
  Map<String, Object?> toJson() => {
        'kind': kind.toJson(),
        'element': element,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SchematicCurrentQuery && other.element == element);

  @override
  int get hashCode => Object.hash(kind, element);

  @override
  String toString() => 'SchematicCurrentQuery(element: $element)';
}

final class SchematicPowerQuery extends SchematicQuery {
  SchematicPowerQuery(String element)
      : element = validateId(element, 'queries.element');

  final String element;

  @override
  QueryKind get kind => QueryKind.power;

  @override
  Map<String, Object?> toJson() => {
        'kind': kind.toJson(),
        'element': element,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SchematicPowerQuery && other.element == element);

  @override
  int get hashCode => Object.hash(kind, element);

  @override
  String toString() => 'SchematicPowerQuery(element: $element)';
}

final class SchematicTheveninQuery extends SchematicQuery {
  SchematicTheveninQuery(
    List<PinRef> port, {
    List<String> exclude = const [],
  })  : port = _validatePair(port, 'queries.port'),
        exclude = _validateExclude(exclude, 'queries.exclude');

  final List<PinRef> port;
  final List<String> exclude;

  @override
  QueryKind get kind => QueryKind.thevenin;

  @override
  Map<String, Object?> toJson() => {
        'kind': kind.toJson(),
        'port': port.map((ref) => ref.toJson()).toList(),
        'exclude': List<String>.from(exclude),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SchematicTheveninQuery &&
          listEquals(other.port, port) &&
          listEquals(other.exclude, exclude));

  @override
  int get hashCode =>
      Object.hash(kind, Object.hashAll(port), Object.hashAll(exclude));

  @override
  String toString() => 'SchematicTheveninQuery(port: $port, exclude: $exclude)';
}

final class SchematicNortonQuery extends SchematicQuery {
  SchematicNortonQuery(
    List<PinRef> port, {
    List<String> exclude = const [],
  })  : port = _validatePair(port, 'queries.port'),
        exclude = _validateExclude(exclude, 'queries.exclude');

  final List<PinRef> port;
  final List<String> exclude;

  @override
  QueryKind get kind => QueryKind.norton;

  @override
  Map<String, Object?> toJson() => {
        'kind': kind.toJson(),
        'port': port.map((ref) => ref.toJson()).toList(),
        'exclude': List<String>.from(exclude),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SchematicNortonQuery &&
          listEquals(other.port, port) &&
          listEquals(other.exclude, exclude));

  @override
  int get hashCode =>
      Object.hash(kind, Object.hashAll(port), Object.hashAll(exclude));

  @override
  String toString() => 'SchematicNortonQuery(port: $port, exclude: $exclude)';
}

sealed class NetlistQuery {
  const NetlistQuery();

  factory NetlistQuery.fromJson(
    Object? json, {
    String field = 'queries',
  }) {
    final map = requireMap(json, field);
    final kind = QueryKind.fromJson(
      requireField(map, 'kind'),
      field: '$field.kind',
    );
    switch (kind) {
      case QueryKind.voltage:
        final betweenField = '$field.between';
        final raw = requireList(requireField(map, 'between'), betweenField);
        if (raw.length != 2) {
          throw FormatException(
            'Field "$betweenField" must have exactly 2 entries.',
          );
        }
        return NetlistVoltageQuery([
          requireNonEmptyString(raw[0], betweenField),
          requireNonEmptyString(raw[1], betweenField),
        ]);
      case QueryKind.current:
        return NetlistCurrentQuery(
          requireValidId(requireField(map, 'element'), '$field.element'),
        );
      case QueryKind.power:
        return NetlistPowerQuery(
          requireValidId(requireField(map, 'element'), '$field.element'),
        );
      case QueryKind.thevenin:
        final portField = '$field.port';
        final raw = requireList(requireField(map, 'port'), portField);
        if (raw.length != 2) {
          throw FormatException(
            'Field "$portField" must have exactly 2 entries.',
          );
        }
        return NetlistTheveninQuery(
          [
            requireNonEmptyString(raw[0], portField),
            requireNonEmptyString(raw[1], portField),
          ],
          exclude: _parseExclude(map, '$field.exclude'),
        );
      case QueryKind.norton:
        final portField = '$field.port';
        final raw = requireList(requireField(map, 'port'), portField);
        if (raw.length != 2) {
          throw FormatException(
            'Field "$portField" must have exactly 2 entries.',
          );
        }
        return NetlistNortonQuery(
          [
            requireNonEmptyString(raw[0], portField),
            requireNonEmptyString(raw[1], portField),
          ],
          exclude: _parseExclude(map, '$field.exclude'),
        );
    }
  }

  QueryKind get kind;
  Map<String, Object?> toJson();
}

final class NetlistVoltageQuery extends NetlistQuery {
  NetlistVoltageQuery(List<String> between)
      : between = _validatePair(
          between
              .map((node) => requireNonEmptyString(node, 'queries.between'))
              .toList(),
          'queries.between',
        );

  final List<String> between;

  @override
  QueryKind get kind => QueryKind.voltage;

  @override
  Map<String, Object?> toJson() => {
        'kind': kind.toJson(),
        'between': List<String>.from(between),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NetlistVoltageQuery && listEquals(other.between, between));

  @override
  int get hashCode => Object.hash(kind, Object.hashAll(between));

  @override
  String toString() => 'NetlistVoltageQuery(between: $between)';
}

final class NetlistCurrentQuery extends NetlistQuery {
  NetlistCurrentQuery(String element)
      : element = validateId(element, 'queries.element');

  final String element;

  @override
  QueryKind get kind => QueryKind.current;

  @override
  Map<String, Object?> toJson() => {
        'kind': kind.toJson(),
        'element': element,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NetlistCurrentQuery && other.element == element);

  @override
  int get hashCode => Object.hash(kind, element);

  @override
  String toString() => 'NetlistCurrentQuery(element: $element)';
}

final class NetlistPowerQuery extends NetlistQuery {
  NetlistPowerQuery(String element)
      : element = validateId(element, 'queries.element');

  final String element;

  @override
  QueryKind get kind => QueryKind.power;

  @override
  Map<String, Object?> toJson() => {
        'kind': kind.toJson(),
        'element': element,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NetlistPowerQuery && other.element == element);

  @override
  int get hashCode => Object.hash(kind, element);

  @override
  String toString() => 'NetlistPowerQuery(element: $element)';
}

final class NetlistTheveninQuery extends NetlistQuery {
  NetlistTheveninQuery(
    List<String> port, {
    List<String> exclude = const [],
  })  : port = _validatePair(
          port
              .map((node) => requireNonEmptyString(node, 'queries.port'))
              .toList(),
          'queries.port',
        ),
        exclude = _validateExclude(exclude, 'queries.exclude');

  final List<String> port;
  final List<String> exclude;

  @override
  QueryKind get kind => QueryKind.thevenin;

  @override
  Map<String, Object?> toJson() => {
        'kind': kind.toJson(),
        'port': List<String>.from(port),
        'exclude': List<String>.from(exclude),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NetlistTheveninQuery &&
          listEquals(other.port, port) &&
          listEquals(other.exclude, exclude));

  @override
  int get hashCode =>
      Object.hash(kind, Object.hashAll(port), Object.hashAll(exclude));

  @override
  String toString() => 'NetlistTheveninQuery(port: $port, exclude: $exclude)';
}

final class NetlistNortonQuery extends NetlistQuery {
  NetlistNortonQuery(
    List<String> port, {
    List<String> exclude = const [],
  })  : port = _validatePair(
          port
              .map((node) => requireNonEmptyString(node, 'queries.port'))
              .toList(),
          'queries.port',
        ),
        exclude = _validateExclude(exclude, 'queries.exclude');

  final List<String> port;
  final List<String> exclude;

  @override
  QueryKind get kind => QueryKind.norton;

  @override
  Map<String, Object?> toJson() => {
        'kind': kind.toJson(),
        'port': List<String>.from(port),
        'exclude': List<String>.from(exclude),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NetlistNortonQuery &&
          listEquals(other.port, port) &&
          listEquals(other.exclude, exclude));

  @override
  int get hashCode =>
      Object.hash(kind, Object.hashAll(port), Object.hashAll(exclude));

  @override
  String toString() => 'NetlistNortonQuery(port: $port, exclude: $exclude)';
}
