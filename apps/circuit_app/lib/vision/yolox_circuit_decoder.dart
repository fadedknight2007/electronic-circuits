import 'dart:math' as math;

import 'package:circuit_vision/circuit_vision.dart';

import 'vision_model_manifest.dart';

/// Single raw decoded detection in upright cropped-image pixel space.
class RawCircuitDetection {
  const RawCircuitDetection({
    required this.classId,
    required this.className,
    required this.score,
    required this.box,
  });

  final int classId;
  final String className;
  final double score;
  final PixelBox box;
}

/// Complete decoded output of [YoloxCircuitDecoder.decode] ready for both
/// masked wire extraction ([excludeBoxes]) and `VisionInput` assembly.
class DecodedCircuitDetections {
  DecodedCircuitDetections({
    required List<RawCircuitDetection> detections,
    required List<DetectedComponent> components,
    required List<DetectedJunction> junctions,
    required List<DetectedText> texts,
    required List<PixelBox> excludeBoxes,
    required this.suppressedByComponentNms,
  }) : detections = List<RawCircuitDetection>.unmodifiable(detections),
       components = List<DetectedComponent>.unmodifiable(components),
       junctions = List<DetectedJunction>.unmodifiable(junctions),
       texts = List<DetectedText>.unmodifiable(texts),
       excludeBoxes = List<PixelBox>.unmodifiable(excludeBoxes);

  final List<RawCircuitDetection> detections;
  final List<DetectedComponent> components;
  final List<DetectedJunction> junctions;
  final List<DetectedText> texts;

  /// Boxes masked out before H/V wire extraction:
  /// - tight/slightly inset component boxes `{0..18, 21}`
  /// - padded text boxes `{20}`
  /// - NEVER includes `junction` (`19`) so wire intersections stay connected.
  final List<PixelBox> excludeBoxes;

  /// Count of lower-scoring overlapping component detections suppressed by
  /// class-agnostic component NMS.
  final int suppressedByComponentNms;

  /// Builds a `VisionInput` v1 combining these detections with extracted wires.
  VisionInput toVisionInput({
    required int width,
    required int height,
    required List<DetectedSegment> segments,
  }) {
    return VisionInput(
      width: width.toDouble(),
      height: height.toDouble(),
      components: components,
      junctions: junctions,
      texts: texts,
      segments: segments,
    );
  }
}

/// Pure-Dart decoder for YOLOX-Nano 22-class ONNX output (`[1, N, 27]`).
///
/// Locked baseline rule matching Python `infer_real_photos.py`:
/// 1. `score = objectness * max(classScores)`
/// 2. Filter `score >= confThreshold` (default `0.25`)
/// 3. Per-class greedy NMS at `nmsIouThreshold = 0.45`
/// 4. Class-agnostic component NMS across `{0..18, 21}` at
///    `componentNmsIouThreshold = 0.45` (`19: junction` and `20: text` stay
///    independent)
class YoloxCircuitDecoder {
  const YoloxCircuitDecoder._();

  static const int numClasses = 22;
  static const int rowStride = 5 + numClasses; // cx, cy, w, h, obj, 22 classes
  static const int junctionClassId = 19;
  static const int textClassId = 20;
  static const int unsupportedClassId = 21;

  static const double defaultConfThreshold = 0.25;
  static const double defaultNmsIouThreshold = 0.45;
  static const double defaultComponentNmsIouThreshold = 0.45;

  /// Component classes participating in class-agnostic component NMS.
  static bool isComponentClass(int classId) =>
      (classId >= 0 && classId <= 18) || classId == unsupportedClassId;

  /// Decodes flat `[1, N, 27]` model output back into upright cropped pixels.
  static DecodedCircuitDetections decode(
    List<num> flatOutput, {
    required double scale,
    required int srcWidth,
    required int srcHeight,
    double confThreshold = defaultConfThreshold,
    double nmsIouThreshold = defaultNmsIouThreshold,
    double componentNmsIouThreshold = defaultComponentNmsIouThreshold,
    bool enableComponentNms = true,
    double componentMaskInsetPx = 1.0,
    double textMaskPadPx = 2.0,
  }) {
    if (flatOutput.isEmpty || flatOutput.length % rowStride != 0) {
      throw FormatException(
        'Expected flat output length divisible by $rowStride (got ${flatOutput.length}).',
      );
    }
    if (scale <= 0.0 || !scale.isFinite) {
      throw FormatException('Invalid letterbox scale: $scale.');
    }
    if (srcWidth <= 0 || srcHeight <= 0) {
      throw FormatException('Invalid source dimensions: ${srcWidth}x$srcHeight.');
    }

    final numRows = flatOutput.length ~/ rowStride;
    final maxW = srcWidth.toDouble();
    final maxH = srcHeight.toDouble();

    final candidatesByClass = <int, List<RawCircuitDetection>>{};
    for (var row = 0; row < numRows; row++) {
      final base = row * rowStride;
      final obj = flatOutput[base + 4].toDouble();
      if (obj <= 0.0 || !obj.isFinite) continue;

      var bestCid = 0;
      var bestClsScore = flatOutput[base + 5].toDouble();
      for (var c = 1; c < numClasses; c++) {
        final cs = flatOutput[base + 5 + c].toDouble();
        if (cs > bestClsScore) {
          bestClsScore = cs;
          bestCid = c;
        }
      }
      final score = (obj * bestClsScore).clamp(0.0, 1.0).toDouble();
      if (score < confThreshold) continue;

      final cx = flatOutput[base].toDouble();
      final cy = flatOutput[base + 1].toDouble();
      final bw = flatOutput[base + 2].toDouble();
      final bh = flatOutput[base + 3].toDouble();
      if (!cx.isFinite || !cy.isFinite || !bw.isFinite || !bh.isFinite) continue;
      if (bw <= 0.0 || bh <= 0.0) continue;

      final x1 = ((cx - bw * 0.5) / scale).clamp(0.0, maxW).toDouble();
      final y1 = ((cy - bh * 0.5) / scale).clamp(0.0, maxH).toDouble();
      final x2 = ((cx + bw * 0.5) / scale).clamp(0.0, maxW).toDouble();
      final y2 = ((cy + bh * 0.5) / scale).clamp(0.0, maxH).toDouble();
      if (x2 <= x1 || y2 <= y1) continue;

      candidatesByClass.putIfAbsent(bestCid, () => <RawCircuitDetection>[]).add(
        RawCircuitDetection(
          classId: bestCid,
          className: kVisionClassesV1[bestCid],
          score: score,
          box: PixelBox(x1, y1, x2, y2),
        ),
      );
    }

    // 1. Per-class greedy NMS.
    final perClassKept = <RawCircuitDetection>[];
    final sortedClassIds = candidatesByClass.keys.toList()..sort();
    for (final cid in sortedClassIds) {
      perClassKept.addAll(_nms(candidatesByClass[cid]!, nmsIouThreshold));
    }

    // 2. Class-agnostic component NMS across {0..18, 21} only.
    final List<RawCircuitDetection> finalDets;
    var suppressedCount = 0;
    if (enableComponentNms) {
      final comp = perClassKept
          .where((d) => isComponentClass(d.classId))
          .toList();
      final nonComp = perClassKept
          .where((d) => !isComponentClass(d.classId))
          .toList();
      final compKept = _nms(comp, componentNmsIouThreshold);
      suppressedCount = comp.length - compKept.length;
      finalDets = <RawCircuitDetection>[...compKept, ...nonComp];
    } else {
      finalDets = perClassKept;
    }
    finalDets.sort((a, b) => b.score.compareTo(a.score));

    // 3. Map into circuit_vision v1 models & wire-mask excludeBoxes.
    final components = <DetectedComponent>[];
    final junctions = <DetectedJunction>[];
    final texts = <DetectedText>[];
    final excludeBoxes = <PixelBox>[];

    for (final d in finalDets) {
      final b = d.box;
      final leftMid = PixelPoint(b.left, b.centerY);
      final rightMid = PixelPoint(b.right, b.centerY);
      final topMid = PixelPoint(b.centerX, b.top);
      final botMid = PixelPoint(b.centerX, b.bottom);

      switch (d.classId) {
        case 0: // resistor_h
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.resistor,
              box: b,
              pins: [leftMid, rightMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 1: // resistor_v
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.resistor,
              box: b,
              pins: [topMid, botMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 2: // vsrc_up -> [plus, minus] = [top, bottom]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.voltageSource,
              box: b,
              pins: [topMid, botMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 3: // vsrc_right -> [right, left]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.voltageSource,
              box: b,
              pins: [rightMid, leftMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 4: // vsrc_down -> [bottom, top]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.voltageSource,
              box: b,
              pins: [botMid, topMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 5: // vsrc_left -> [left, right]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.voltageSource,
              box: b,
              pins: [leftMid, rightMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 6: // isrc_up -> [tail, head] = [bottom, top]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.currentSource,
              box: b,
              pins: [botMid, topMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 7: // isrc_right -> [left, right]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.currentSource,
              box: b,
              pins: [leftMid, rightMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 8: // isrc_down -> [top, bottom]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.currentSource,
              box: b,
              pins: [topMid, botMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 9: // isrc_left -> [right, left]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.currentSource,
              box: b,
              pins: [rightMid, leftMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 10: // dvsrc_up -> [plus, minus] = [top, bottom]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.dependentVoltageSource,
              box: b,
              pins: [topMid, botMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 11: // dvsrc_right -> [right, left]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.dependentVoltageSource,
              box: b,
              pins: [rightMid, leftMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 12: // dvsrc_down -> [bottom, top]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.dependentVoltageSource,
              box: b,
              pins: [botMid, topMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 13: // dvsrc_left -> [left, right]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.dependentVoltageSource,
              box: b,
              pins: [leftMid, rightMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 14: // disrc_up -> [tail, head] = [bottom, top]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.dependentCurrentSource,
              box: b,
              pins: [botMid, topMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 15: // disrc_right -> [left, right]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.dependentCurrentSource,
              box: b,
              pins: [leftMid, rightMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 16: // disrc_down -> [top, bottom]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.dependentCurrentSource,
              box: b,
              pins: [topMid, botMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 17: // disrc_left -> [right, left]
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.dependentCurrentSource,
              box: b,
              pins: [rightMid, leftMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case 18: // ground -> strictly 1 pin at top midpoint
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.ground,
              box: b,
              pins: [topMid],
              score: d.score,
              polarityKnown: true,
            ),
          );
        case junctionClassId: // 19 -> NEVER added to excludeBoxes
          junctions.add(
            DetectedJunction(
              point: PixelPoint(b.centerX, b.centerY),
              score: d.score,
            ),
          );
        case textClassId: // 20 -> masked with small outward pad
          texts.add(DetectedText(box: b));
          excludeBoxes.add(
            _padBox(b, textMaskPadPx, maxW, maxH),
          );
        case unsupportedClassId: // 21
          components.add(
            DetectedComponent(
              kind: DetectedComponentKind.unsupported,
              box: b,
              pins: const [],
              score: d.score,
              polarityKnown: true,
            ),
          );
      }

      if (isComponentClass(d.classId)) {
        excludeBoxes.add(_insetBox(b, componentMaskInsetPx));
      }
    }

    return DecodedCircuitDetections(
      detections: finalDets,
      components: components,
      junctions: junctions,
      texts: texts,
      excludeBoxes: excludeBoxes,
      suppressedByComponentNms: suppressedCount,
    );
  }

  static PixelBox _insetBox(PixelBox b, double inset) {
    if (inset <= 0.0) return b;
    final maxInsetX = math.max(0.0, (b.width - 2.0) * 0.5);
    final maxInsetY = math.max(0.0, (b.height - 2.0) * 0.5);
    final ix = math.min(inset, maxInsetX);
    final iy = math.min(inset, maxInsetY);
    return PixelBox(b.left + ix, b.top + iy, b.right - ix, b.bottom - iy);
  }

  static PixelBox _padBox(PixelBox b, double pad, double maxW, double maxH) {
    if (pad <= 0.0) return b;
    return PixelBox(
      (b.left - pad).clamp(0.0, maxW).toDouble(),
      (b.top - pad).clamp(0.0, maxH).toDouble(),
      (b.right + pad).clamp(0.0, maxW).toDouble(),
      (b.bottom + pad).clamp(0.0, maxH).toDouble(),
    );
  }

  static List<RawCircuitDetection> _nms(
    List<RawCircuitDetection> detections,
    double iouThreshold,
  ) {
    if (detections.length <= 1) return detections;
    final sorted = List<RawCircuitDetection>.of(detections)
      ..sort((a, b) => b.score.compareTo(a.score));
    final kept = <RawCircuitDetection>[];
    for (final cand in sorted) {
      var suppress = false;
      for (final existing in kept) {
        if (cand.box.iou(existing.box) > iouThreshold) {
          suppress = true;
          break;
        }
      }
      if (!suppress) kept.add(cand);
    }
    return kept;
  }
}
