import 'package:circuit_core/circuit_core.dart';

double _requireFinite(double value, String field) {
  if (!value.isFinite) {
    throw FormatException('Field "$field" must be finite (got $value).');
  }
  return value;
}

double _requirePositiveFinite(double value, String field) {
  final finite = _requireFinite(value, field);
  if (finite <= 0.0) {
    throw FormatException('Field "$field" must be > 0 (got $value).');
  }
  return finite;
}

double _requireNonNegativeFinite(double value, String field) {
  final finite = _requireFinite(value, field);
  if (finite < 0.0) {
    throw FormatException('Field "$field" must be >= 0 (got $value).');
  }
  return finite;
}

double _requireScore(double value, String field) {
  final finite = _requireFinite(value, field);
  if (finite < 0.0 || finite > 1.0) {
    throw FormatException(
      'Field "$field" must be between 0 and 1 (got $value).',
    );
  }
  return finite;
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}

Map<String, Object?> _requireJsonMap(Object? value, String field) {
  if (value is! Map) {
    throw FormatException('Field "$field" must be a JSON object.');
  }
  final result = <String, Object?>{};
  for (final entry in value.entries) {
    if (entry.key is! String) {
      throw FormatException('Field "$field" must have string keys.');
    }
    result[entry.key as String] = entry.value;
  }
  return result;
}

double _readJsonDouble(Map<String, Object?> map, String key, String context) {
  if (!map.containsKey(key)) {
    throw FormatException('Missing required field "$context.$key".');
  }
  final raw = map[key];
  if (raw is! num) {
    throw FormatException(
      'Field "$context.$key" must be a number (got ${raw.runtimeType}).',
    );
  }
  return _requireFinite(raw.toDouble(), '$context.$key');
}

bool _readJsonBool(
  Map<String, Object?> map,
  String key,
  String context, {
  bool? defaultValue,
}) {
  if (!map.containsKey(key)) {
    if (defaultValue != null) return defaultValue;
    throw FormatException('Missing required field "$context.$key".');
  }
  final raw = map[key];
  if (raw is! bool) {
    throw FormatException(
      'Field "$context.$key" must be a boolean (got ${raw.runtimeType}).',
    );
  }
  return raw;
}

List<T> _readJsonList<T>(
  Map<String, Object?> map,
  String key,
  String context,
  T Function(Object? item, String itemContext) parseItem, {
  bool optional = false,
}) {
  if (!map.containsKey(key)) {
    if (optional) return const [];
    throw FormatException('Missing required field "$context.$key".');
  }
  final raw = map[key];
  if (raw is! List) {
    throw FormatException(
      'Field "$context.$key" must be a JSON array (got ${raw.runtimeType}).',
    );
  }
  return [
    for (var i = 0; i < raw.length; i++) parseItem(raw[i], '$context.$key[$i]'),
  ];
}

DetectedComponentKind _parseComponentKind(Object? raw, String context) {
  if (raw is! String) {
    throw FormatException(
      'Field "$context" must be a string (got ${raw.runtimeType}).',
    );
  }
  for (final kind in DetectedComponentKind.values) {
    if (kind.name == raw) return kind;
  }
  throw FormatException('Unknown component kind "$raw" in "$context".');
}

class PixelPoint {
  PixelPoint(double x, double y)
      : x = _requireFinite(x, 'x'),
        y = _requireFinite(y, 'y');

  factory PixelPoint.fromJson(Object? json, {String context = 'point'}) {
    final map = _requireJsonMap(json, context);
    return PixelPoint(
      _readJsonDouble(map, 'x', context),
      _readJsonDouble(map, 'y', context),
    );
  }

  final double x;
  final double y;

  Map<String, Object?> toJson() => {'x': x, 'y': y};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PixelPoint && other.x == x && other.y == y);

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'PixelPoint($x, $y)';
}

class PixelBox {
  PixelBox(double left, double top, double right, double bottom)
      : left = _requireFinite(left, 'left'),
        top = _requireFinite(top, 'top'),
        right = _requireFinite(right, 'right'),
        bottom = _requireFinite(bottom, 'bottom') {
    if (this.right < this.left) {
      throw FormatException('Box "right" ($right) must be >= "left" ($left).');
    }
    if (this.bottom < this.top) {
      throw FormatException('Box "bottom" ($bottom) must be >= "top" ($top).');
    }
  }

  factory PixelBox.fromJson(Object? json, {String context = 'box'}) {
    final map = _requireJsonMap(json, context);
    return PixelBox(
      _readJsonDouble(map, 'left', context),
      _readJsonDouble(map, 'top', context),
      _readJsonDouble(map, 'right', context),
      _readJsonDouble(map, 'bottom', context),
    );
  }

  final double left;
  final double top;
  final double right;
  final double bottom;

  Map<String, Object?> toJson() => {
        'left': left,
        'top': top,
        'right': right,
        'bottom': bottom,
      };

  double get width => right - left;
  double get height => bottom - top;
  double get centerX => (left + right) / 2.0;
  double get centerY => (top + bottom) / 2.0;
  double get area => width * height;

  double iou(PixelBox other) {
    final interLeft = left > other.left ? left : other.left;
    final interTop = top > other.top ? top : other.top;
    final interRight = right < other.right ? right : other.right;
    final interBottom = bottom < other.bottom ? bottom : other.bottom;
    final interW = interRight - interLeft;
    final interH = interBottom - interTop;
    if (interW <= 0.0 || interH <= 0.0) {
      return 0.0;
    }
    final interArea = interW * interH;
    final unionArea = area + other.area - interArea;
    if (unionArea <= 0.0) {
      return 0.0;
    }
    return interArea / unionArea;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PixelBox &&
          other.left == left &&
          other.top == top &&
          other.right == right &&
          other.bottom == bottom);

  @override
  int get hashCode => Object.hash(left, top, right, bottom);

  @override
  String toString() => 'PixelBox($left, $top, $right, $bottom)';
}

enum DetectedComponentKind {
  resistor,
  voltageSource,
  currentSource,
  dependentVoltageSource,
  dependentCurrentSource,
  ground,
  unsupported,
}

List<PixelPoint> _validateComponentPins(
  DetectedComponentKind kind,
  List<PixelPoint> pins,
) {
  switch (kind) {
    case DetectedComponentKind.ground:
      if (pins.length != 1) {
        throw FormatException(
          'Ground component must have exactly 1 pin (got ${pins.length}).',
        );
      }
    case DetectedComponentKind.unsupported:
      break;
    case DetectedComponentKind.resistor:
    case DetectedComponentKind.voltageSource:
    case DetectedComponentKind.currentSource:
    case DetectedComponentKind.dependentVoltageSource:
    case DetectedComponentKind.dependentCurrentSource:
      if (pins.length != 2) {
        throw FormatException(
          'Component "$kind" must have exactly 2 pins (got ${pins.length}).',
        );
      }
  }
  return List<PixelPoint>.unmodifiable(pins);
}

class DetectedComponent {
  DetectedComponent({
    required this.kind,
    required this.box,
    required List<PixelPoint> pins,
    required double score,
    this.polarityKnown = true,
  })  : pins = _validateComponentPins(kind, pins),
        score = _requireScore(score, 'component.score');

  factory DetectedComponent.fromJson(
    Object? json, {
    String context = 'component',
  }) {
    final map = _requireJsonMap(json, context);
    if (!map.containsKey('box')) {
      throw FormatException('Missing required field "$context.box".');
    }
    return DetectedComponent(
      kind: _parseComponentKind(map['kind'], '$context.kind'),
      box: PixelBox.fromJson(map['box'], context: '$context.box'),
      pins: _readJsonList(
        map,
        'pins',
        context,
        (item, itemCtx) => PixelPoint.fromJson(item, context: itemCtx),
      ),
      score: _readJsonDouble(map, 'score', context),
      polarityKnown: _readJsonBool(
        map,
        'polarityKnown',
        context,
        defaultValue: true,
      ),
    );
  }

  final DetectedComponentKind kind;
  final PixelBox box;

  /// Two points for two-terminal parts (voltage: [plus, minus]; current:
  /// [tail, head]), one point for ground, zero or more for unsupported.
  final List<PixelPoint> pins;
  final double score;
  final bool polarityKnown;

  Map<String, Object?> toJson() => {
        'kind': kind.name,
        'box': box.toJson(),
        'pins': [for (final pin in pins) pin.toJson()],
        'score': score,
        'polarityKnown': polarityKnown,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DetectedComponent &&
          other.kind == kind &&
          other.box == box &&
          _listEquals(other.pins, pins) &&
          other.score == score &&
          other.polarityKnown == polarityKnown);

  @override
  int get hashCode => Object.hash(
        kind,
        box,
        Object.hashAll(pins),
        score,
        polarityKnown,
      );

  @override
  String toString() => 'DetectedComponent(kind: $kind, box: $box, pins: $pins, '
      'score: $score, polarityKnown: $polarityKnown)';
}

class DetectedJunction {
  DetectedJunction({required this.point, required double score})
      : score = _requireScore(score, 'junction.score');

  factory DetectedJunction.fromJson(
    Object? json, {
    String context = 'junction',
  }) {
    final map = _requireJsonMap(json, context);
    if (!map.containsKey('point')) {
      throw FormatException('Missing required field "$context.point".');
    }
    return DetectedJunction(
      point: PixelPoint.fromJson(map['point'], context: '$context.point'),
      score: _readJsonDouble(map, 'score', context),
    );
  }

  final PixelPoint point;
  final double score;

  Map<String, Object?> toJson() => {
        'point': point.toJson(),
        'score': score,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DetectedJunction &&
          other.point == point &&
          other.score == score);

  @override
  int get hashCode => Object.hash(point, score);

  @override
  String toString() => 'DetectedJunction(point: $point, score: $score)';
}

class DetectedText {
  const DetectedText({required this.box});

  factory DetectedText.fromJson(Object? json, {String context = 'text'}) {
    final map = _requireJsonMap(json, context);
    if (!map.containsKey('box')) {
      throw FormatException('Missing required field "$context.box".');
    }
    return DetectedText(
      box: PixelBox.fromJson(map['box'], context: '$context.box'),
    );
  }

  final PixelBox box;

  Map<String, Object?> toJson() => {'box': box.toJson()};

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is DetectedText && other.box == box);

  @override
  int get hashCode => box.hashCode;

  @override
  String toString() => 'DetectedText(box: $box)';
}

class DetectedSegment {
  DetectedSegment({required this.p1, required this.p2, required double score})
      : score = _requireScore(score, 'segment.score');

  factory DetectedSegment.fromJson(
    Object? json, {
    String context = 'segment',
  }) {
    final map = _requireJsonMap(json, context);
    if (!map.containsKey('p1')) {
      throw FormatException('Missing required field "$context.p1".');
    }
    if (!map.containsKey('p2')) {
      throw FormatException('Missing required field "$context.p2".');
    }
    return DetectedSegment(
      p1: PixelPoint.fromJson(map['p1'], context: '$context.p1'),
      p2: PixelPoint.fromJson(map['p2'], context: '$context.p2'),
      score: _readJsonDouble(map, 'score', context),
    );
  }

  final PixelPoint p1;
  final PixelPoint p2;
  final double score;

  Map<String, Object?> toJson() => {
        'p1': p1.toJson(),
        'p2': p2.toJson(),
        'score': score,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DetectedSegment &&
          other.p1 == p1 &&
          other.p2 == p2 &&
          other.score == score);

  @override
  int get hashCode => Object.hash(p1, p2, score);

  @override
  String toString() => 'DetectedSegment(p1: $p1, p2: $p2, score: $score)';
}

class VisionInput {
  VisionInput({
    required double width,
    required double height,
    List<DetectedComponent> components = const [],
    List<DetectedJunction> junctions = const [],
    List<DetectedText> texts = const [],
    List<DetectedSegment> segments = const [],
  })  : width = _requirePositiveFinite(width, 'width'),
        height = _requirePositiveFinite(height, 'height'),
        components = List<DetectedComponent>.unmodifiable(components),
        junctions = List<DetectedJunction>.unmodifiable(junctions),
        texts = List<DetectedText>.unmodifiable(texts),
        segments = List<DetectedSegment>.unmodifiable(segments);

  static const int schemaVersion = 1;

  factory VisionInput.fromJson(Object? json) {
    final map = _requireJsonMap(json, 'visionInput');
    if (!map.containsKey('version')) {
      throw const FormatException('Missing required field "version".');
    }
    final version = map['version'];
    if (version is! int || version != schemaVersion) {
      throw FormatException(
        'Unsupported VisionInput version: $version (expected $schemaVersion).',
      );
    }
    return VisionInput(
      width: _readJsonDouble(map, 'width', 'visionInput'),
      height: _readJsonDouble(map, 'height', 'visionInput'),
      components: _readJsonList(
        map,
        'components',
        'visionInput',
        (item, ctx) => DetectedComponent.fromJson(item, context: ctx),
        optional: true,
      ),
      junctions: _readJsonList(
        map,
        'junctions',
        'visionInput',
        (item, ctx) => DetectedJunction.fromJson(item, context: ctx),
        optional: true,
      ),
      texts: _readJsonList(
        map,
        'texts',
        'visionInput',
        (item, ctx) => DetectedText.fromJson(item, context: ctx),
        optional: true,
      ),
      segments: _readJsonList(
        map,
        'segments',
        'visionInput',
        (item, ctx) => DetectedSegment.fromJson(item, context: ctx),
        optional: true,
      ),
    );
  }

  final double width;
  final double height;
  final List<DetectedComponent> components;
  final List<DetectedJunction> junctions;
  final List<DetectedText> texts;
  final List<DetectedSegment> segments;

  Map<String, Object?> toJson() => {
        'version': schemaVersion,
        'width': width,
        'height': height,
        'components': [for (final c in components) c.toJson()],
        'junctions': [for (final j in junctions) j.toJson()],
        'texts': [for (final t in texts) t.toJson()],
        'segments': [for (final s in segments) s.toJson()],
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VisionInput &&
          other.width == width &&
          other.height == height &&
          _listEquals(other.components, components) &&
          _listEquals(other.junctions, junctions) &&
          _listEquals(other.texts, texts) &&
          _listEquals(other.segments, segments));

  @override
  int get hashCode => Object.hash(
        width,
        height,
        Object.hashAll(components),
        Object.hashAll(junctions),
        Object.hashAll(texts),
        Object.hashAll(segments),
      );

  @override
  String toString() => 'VisionInput(width: $width, height: $height, '
      'components: ${components.length}, junctions: ${junctions.length}, '
      'texts: ${texts.length}, segments: ${segments.length})';
}

class VisionConfig {
  VisionConfig({
    double minScore = 0.25,
    double nmsIouThreshold = 0.5,
    double maxOrthoAngleDegrees = 10.0,
    double mergeGapRatio = 0.25,
    double closeGapRatio = 0.35,
    double snapClusterRatio = 0.2,
    double gridCellRatio = 0.25,
    double junctionMatchRatio = 0.2,
    double collinearOffsetRatio = 0.15,
  })  : minScore = _requireScore(minScore, 'minScore'),
        nmsIouThreshold = _requireScore(nmsIouThreshold, 'nmsIouThreshold'),
        maxOrthoAngleDegrees = _validateOrthoAngle(maxOrthoAngleDegrees),
        mergeGapRatio = _requireNonNegativeFinite(
          mergeGapRatio,
          'mergeGapRatio',
        ),
        closeGapRatio = _requireNonNegativeFinite(
          closeGapRatio,
          'closeGapRatio',
        ),
        snapClusterRatio = _requireNonNegativeFinite(
          snapClusterRatio,
          'snapClusterRatio',
        ),
        gridCellRatio = _requirePositiveFinite(gridCellRatio, 'gridCellRatio'),
        junctionMatchRatio = _requireNonNegativeFinite(
          junctionMatchRatio,
          'junctionMatchRatio',
        ),
        collinearOffsetRatio = _requireNonNegativeFinite(
          collinearOffsetRatio,
          'collinearOffsetRatio',
        );

  final double minScore;
  final double nmsIouThreshold;
  final double maxOrthoAngleDegrees;
  final double mergeGapRatio;
  final double closeGapRatio;
  final double snapClusterRatio;
  final double gridCellRatio;
  final double junctionMatchRatio;
  final double collinearOffsetRatio;

  static double _validateOrthoAngle(double deg) {
    final finite = _requireFinite(deg, 'maxOrthoAngleDegrees');
    if (finite < 0.0 || finite >= 45.0) {
      throw FormatException(
        'Field "maxOrthoAngleDegrees" must be in [0, 45) (got $deg).',
      );
    }
    return finite;
  }
}

enum VisionWarningCode {
  noComponents,
  lowScoreDropped,
  unsupported,
  diagonalSegment,
  degenerateComponent,
  unconnectedCrossing,
  unusedJunction,
  danglingPin,
  noGround,
  polarityUnknown,
  controlKindUnknown,
}

class VisionWarning {
  VisionWarning({required this.code, List<String> partIds = const [], this.box})
      : partIds = List<String>.unmodifiable(partIds);

  final VisionWarningCode code;
  final List<String> partIds;
  final PixelBox? box;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VisionWarning &&
          other.code == code &&
          _listEquals(other.partIds, partIds) &&
          other.box == box);

  @override
  int get hashCode => Object.hash(code, Object.hashAll(partIds), box);

  @override
  String toString() =>
      'VisionWarning(code: $code, partIds: $partIds, box: $box)';
}

class VisionResult {
  VisionResult({
    required this.schematic,
    required Map<String, PixelBox> sourceBoxes,
    required List<VisionWarning> warnings,
  })  : sourceBoxes = Map<String, PixelBox>.unmodifiable(sourceBoxes),
        warnings = List<VisionWarning>.unmodifiable(warnings);

  final Schematic schematic;
  final Map<String, PixelBox> sourceBoxes;
  final List<VisionWarning> warnings;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VisionResult &&
          other.schematic == schematic &&
          _mapEquals(other.sourceBoxes, sourceBoxes) &&
          _listEquals(other.warnings, warnings));

  @override
  int get hashCode => Object.hash(
        schematic,
        Object.hashAllUnordered(
          sourceBoxes.entries.map((e) => Object.hash(e.key, e.value)),
        ),
        Object.hashAll(warnings),
      );

  @override
  String toString() =>
      'VisionResult(schematic: $schematic, sourceBoxes: $sourceBoxes, '
      'warnings: $warnings)';
}
