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

class PixelPoint {
  PixelPoint(double x, double y)
      : x = _requireFinite(x, 'x'),
        y = _requireFinite(y, 'y');

  final double x;
  final double y;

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

  final double left;
  final double top;
  final double right;
  final double bottom;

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

  final DetectedComponentKind kind;
  final PixelBox box;

  /// Two points for two-terminal parts (voltage: [plus, minus]; current:
  /// [tail, head]), one point for ground, zero or more for unsupported.
  final List<PixelPoint> pins;
  final double score;
  final bool polarityKnown;
}

class DetectedJunction {
  DetectedJunction({required this.point, required double score})
      : score = _requireScore(score, 'junction.score');

  final PixelPoint point;
  final double score;
}

class DetectedText {
  const DetectedText({required this.box});

  final PixelBox box;
}

class DetectedSegment {
  DetectedSegment({required this.p1, required this.p2, required double score})
      : score = _requireScore(score, 'segment.score');

  final PixelPoint p1;
  final PixelPoint p2;
  final double score;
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

  final double width;
  final double height;
  final List<DetectedComponent> components;
  final List<DetectedJunction> junctions;
  final List<DetectedText> texts;
  final List<DetectedSegment> segments;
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
