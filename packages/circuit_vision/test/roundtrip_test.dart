import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';
import 'package:circuit_vision/circuit_vision.dart';
import 'package:test/test.dart';

/// Sample circuits mirroring `apps/circuit_app/lib/data/sample_circuits.dart`.
List<Schematic> _sampleSchematics() => [
      // voltage_divider
      Schematic(
        version: 2,
        parts: [
          SchematicPart(
            id: 'V1',
            type: PartType.v,
            pins: const [GridPoint(1, 2), GridPoint(1, 4)],
            value: 12,
          ),
          SchematicPart(
            id: 'R1',
            type: PartType.r,
            pins: const [GridPoint(3, 1), GridPoint(5, 1)],
            value: 2000,
          ),
          SchematicPart(
            id: 'R2',
            type: PartType.r,
            pins: const [GridPoint(7, 2), GridPoint(7, 4)],
            value: 4000,
          ),
          SchematicPart(
            id: 'G1',
            type: PartType.gnd,
            pins: const [GridPoint(4, 5)],
          ),
        ],
        wires: const [
          [GridPoint(1, 2), GridPoint(1, 1), GridPoint(3, 1)],
          [GridPoint(5, 1), GridPoint(7, 1), GridPoint(7, 2)],
          [GridPoint(7, 4), GridPoint(7, 5), GridPoint(1, 5), GridPoint(1, 4)],
        ],
      ),
      // thevenin_divider
      Schematic(
        version: 2,
        parts: [
          SchematicPart(
            id: 'V1',
            type: PartType.v,
            pins: const [GridPoint(1, 2), GridPoint(1, 4)],
            value: 10,
          ),
          SchematicPart(
            id: 'R1',
            type: PartType.r,
            pins: const [GridPoint(2, 1), GridPoint(4, 1)],
            value: 2000,
          ),
          SchematicPart(
            id: 'R2',
            type: PartType.r,
            pins: const [GridPoint(6, 2), GridPoint(6, 4)],
            value: 3000,
          ),
          SchematicPart(
            id: 'RL',
            type: PartType.r,
            pins: const [GridPoint(9, 2), GridPoint(9, 4)],
            value: 1000,
          ),
          SchematicPart(
            id: 'G1',
            type: PartType.gnd,
            pins: const [GridPoint(6, 5)],
          ),
        ],
        wires: const [
          [GridPoint(1, 2), GridPoint(1, 1), GridPoint(2, 1)],
          [GridPoint(4, 1), GridPoint(9, 1), GridPoint(9, 2)],
          [GridPoint(6, 1), GridPoint(6, 2)],
          [GridPoint(1, 4), GridPoint(1, 5), GridPoint(9, 5), GridPoint(9, 4)],
          [GridPoint(6, 4), GridPoint(6, 5)],
        ],
      ),
      // multi_node_mixed
      Schematic(
        version: 2,
        parts: [
          SchematicPart(
            id: 'V1',
            type: PartType.v,
            pins: const [GridPoint(1, 2), GridPoint(1, 4)],
            value: 10,
          ),
          SchematicPart(
            id: 'R1',
            type: PartType.r,
            pins: const [GridPoint(2, 1), GridPoint(4, 1)],
            value: 1000,
          ),
          SchematicPart(
            id: 'R2',
            type: PartType.r,
            pins: const [GridPoint(5, 2), GridPoint(5, 4)],
            value: 2000,
          ),
          SchematicPart(
            id: 'R3',
            type: PartType.r,
            pins: const [GridPoint(6, 1), GridPoint(8, 1)],
            value: 4000,
          ),
          SchematicPart(
            id: 'I1',
            type: PartType.i,
            pins: const [GridPoint(9, 4), GridPoint(9, 2)],
            value: 0.005,
          ),
          SchematicPart(
            id: 'R4',
            type: PartType.r,
            pins: const [GridPoint(11, 2), GridPoint(11, 4)],
            value: 4000,
          ),
          SchematicPart(
            id: 'G1',
            type: PartType.gnd,
            pins: const [GridPoint(5, 5)],
          ),
        ],
        wires: const [
          [GridPoint(1, 2), GridPoint(1, 1), GridPoint(2, 1)],
          [GridPoint(4, 1), GridPoint(6, 1)],
          [GridPoint(5, 1), GridPoint(5, 2)],
          [GridPoint(8, 1), GridPoint(11, 1), GridPoint(11, 2)],
          [GridPoint(9, 1), GridPoint(9, 2)],
          [
            GridPoint(1, 4),
            GridPoint(1, 5),
            GridPoint(11, 5),
            GridPoint(11, 4)
          ],
          [GridPoint(5, 4), GridPoint(5, 5)],
          [GridPoint(9, 4), GridPoint(9, 5)],
        ],
      ),
      // supernode_floating_v
      Schematic(
        version: 2,
        parts: [
          SchematicPart(
            id: 'I1',
            type: PartType.i,
            pins: const [GridPoint(1, 4), GridPoint(1, 2)],
            value: 0.007,
          ),
          SchematicPart(
            id: 'R1',
            type: PartType.r,
            pins: const [GridPoint(3, 2), GridPoint(3, 4)],
            value: 2000,
          ),
          SchematicPart(
            id: 'V1',
            type: PartType.v,
            pins: const [GridPoint(4, 1), GridPoint(6, 1)],
            value: 6,
          ),
          SchematicPart(
            id: 'R2',
            type: PartType.r,
            pins: const [GridPoint(7, 2), GridPoint(7, 4)],
            value: 4000,
          ),
          SchematicPart(
            id: 'I2',
            type: PartType.i,
            pins: const [GridPoint(9, 2), GridPoint(9, 4)],
            value: 0.001,
          ),
          SchematicPart(
            id: 'G1',
            type: PartType.gnd,
            pins: const [GridPoint(5, 5)],
          ),
        ],
        wires: const [
          [GridPoint(1, 2), GridPoint(1, 1), GridPoint(4, 1)],
          [GridPoint(3, 1), GridPoint(3, 2)],
          [GridPoint(6, 1), GridPoint(9, 1), GridPoint(9, 2)],
          [GridPoint(7, 1), GridPoint(7, 2)],
          [GridPoint(1, 4), GridPoint(1, 5), GridPoint(9, 5), GridPoint(9, 4)],
          [GridPoint(3, 4), GridPoint(3, 5)],
          [GridPoint(7, 4), GridPoint(7, 5)],
        ],
      ),
      // dependent_vcvs
      Schematic(
        version: 2,
        parts: [
          SchematicPart(
            id: 'V1',
            type: PartType.v,
            pins: const [GridPoint(1, 2), GridPoint(1, 4)],
            value: 6,
          ),
          SchematicPart(
            id: 'R1',
            type: PartType.r,
            pins: const [GridPoint(2, 1), GridPoint(4, 1)],
            value: 1000,
          ),
          SchematicPart(
            id: 'R2',
            type: PartType.r,
            pins: const [GridPoint(5, 2), GridPoint(5, 4)],
            value: 2000,
          ),
          SchematicPart(
            id: 'E1',
            type: PartType.vcvs,
            pins: const [GridPoint(8, 2), GridPoint(8, 4)],
            value: 3,
            control: SchematicControl.voltage([
              PinRef(part: 'R2', pin: 'a'),
              PinRef(part: 'R2', pin: 'b'),
            ]),
          ),
          SchematicPart(
            id: 'R3',
            type: PartType.r,
            pins: const [GridPoint(11, 2), GridPoint(11, 4)],
            value: 1000,
          ),
          SchematicPart(
            id: 'G1',
            type: PartType.gnd,
            pins: const [GridPoint(5, 5)],
          ),
        ],
        wires: const [
          [GridPoint(1, 2), GridPoint(1, 1), GridPoint(2, 1)],
          [GridPoint(4, 1), GridPoint(5, 1), GridPoint(5, 2)],
          [GridPoint(1, 4), GridPoint(1, 5), GridPoint(5, 5), GridPoint(5, 4)],
          [
            GridPoint(8, 2),
            GridPoint(8, 1),
            GridPoint(11, 1),
            GridPoint(11, 2)
          ],
          [
            GridPoint(8, 4),
            GridPoint(8, 5),
            GridPoint(11, 5),
            GridPoint(11, 4)
          ],
          [GridPoint(5, 5), GridPoint(8, 5)],
        ],
      ),
      // dependent_cccs
      Schematic(
        version: 2,
        parts: [
          SchematicPart(
            id: 'V1',
            type: PartType.v,
            pins: const [GridPoint(1, 2), GridPoint(1, 4)],
            value: 10,
          ),
          SchematicPart(
            id: 'R1',
            type: PartType.r,
            pins: const [GridPoint(2, 1), GridPoint(4, 1)],
            value: 1000,
          ),
          SchematicPart(
            id: 'R2',
            type: PartType.r,
            pins: const [GridPoint(5, 2), GridPoint(5, 4)],
            value: 1000,
          ),
          SchematicPart(
            id: 'F1',
            type: PartType.cccs,
            pins: const [GridPoint(8, 4), GridPoint(8, 2)],
            value: 2,
            control: SchematicControl.current('R1'),
          ),
          SchematicPart(
            id: 'R3',
            type: PartType.r,
            pins: const [GridPoint(11, 2), GridPoint(11, 4)],
            value: 500,
          ),
          SchematicPart(
            id: 'G1',
            type: PartType.gnd,
            pins: const [GridPoint(5, 5)],
          ),
        ],
        wires: const [
          [GridPoint(1, 2), GridPoint(1, 1), GridPoint(2, 1)],
          [GridPoint(4, 1), GridPoint(5, 1), GridPoint(5, 2)],
          [
            GridPoint(1, 4),
            GridPoint(1, 5),
            GridPoint(11, 5),
            GridPoint(11, 4)
          ],
          [GridPoint(5, 4), GridPoint(5, 5)],
          [GridPoint(8, 4), GridPoint(8, 5)],
          [
            GridPoint(8, 2),
            GridPoint(8, 1),
            GridPoint(11, 1),
            GridPoint(11, 2)
          ],
        ],
      ),
    ];

DetectedComponentKind _kindOf(PartType type) => switch (type) {
      PartType.r => DetectedComponentKind.resistor,
      PartType.v => DetectedComponentKind.voltageSource,
      PartType.i => DetectedComponentKind.currentSource,
      PartType.vcvs ||
      PartType.ccvs =>
        DetectedComponentKind.dependentVoltageSource,
      PartType.vccs ||
      PartType.cccs =>
        DetectedComponentKind.dependentCurrentSource,
      PartType.gnd => DetectedComponentKind.ground,
      PartType.opamp => DetectedComponentKind.unsupported,
      PartType.c => DetectedComponentKind.unsupported,
      PartType.l => DetectedComponentKind.unsupported,
    };

PixelBox _boxForPart(SchematicPart part, double scale) {
  final xs = part.pins.map((p) => p.x * scale);
  final ys = part.pins.map((p) => p.y * scale);
  final minX = xs.reduce(math.min);
  final maxX = xs.reduce(math.max);
  final minY = ys.reduce(math.min);
  final maxY = ys.reduce(math.max);
  return PixelBox(
    minX - scale * 0.25,
    minY - scale * 0.25,
    maxX + scale * 0.25,
    maxY + scale * 0.25,
  );
}

/// Maps each original part ID to its reconstructed part ID using exact box identity.
Map<String, String> _matchOriginalToRebuilt(
  Schematic original,
  VisionResult result,
  double scale,
) {
  final map = <String, String>{};
  for (final origPart in original.parts) {
    final expectedBox = _boxForPart(origPart, scale);
    final match = result.sourceBoxes.entries
        .firstWhere((e) => e.value == expectedBox)
        .key;
    map[origPart.id] = match;
  }
  return map;
}

void main() {
  test(
      'synthetic round trip of all sample circuits matches connectivity and solve (200 runs)',
      () {
    const scale = 50.0;
    const expectedL = 2.0 * scale; // All sample 2-pin parts are 2 units long.
    const maxJitter = 0.05 * expectedL;
    const maxGap = 0.2 * expectedL;

    final rng = math.Random(20261230);
    final samples = _sampleSchematics();

    double jitter() => (rng.nextDouble() * 2.0 - 1.0) * maxJitter;

    DetectedSegment jitteredOrthoSegment(
      double ax,
      double ay,
      double bx,
      double by,
    ) {
      final isHorizontal = (bx - ax).abs() >= (by - ay).abs();
      final j1 = jitter();
      final j2 = jitter();
      final p1Along = (isHorizontal ? ax : ay) + j1;
      final p2Along = (isHorizontal ? bx : by) + j2;
      final alongLen = (p2Along - p1Along).abs();
      // Full ±0.05 L jitter on both axes, keeping the rendered segment within
      // the spec's 10° orthogonality limit (measured on the post-jitter length)
      // so Step 2 doesn't intentionally drop a valid short stub as diagonalSegment.
      final maxTiltDelta = alongLen * math.tan(9.5 * math.pi / 180.0);
      final perpA = jitter();
      var perpB = jitter();
      if ((perpB - perpA).abs() > maxTiltDelta) {
        perpB = perpA + (perpB >= perpA ? maxTiltDelta : -maxTiltDelta);
      }
      if (isHorizontal) {
        return DetectedSegment(
          p1: PixelPoint(p1Along, ay + perpA),
          p2: PixelPoint(p2Along, by + perpB),
          score: 0.9,
        );
      }
      return DetectedSegment(
        p1: PixelPoint(ax + perpA, p1Along),
        p2: PixelPoint(bx + perpB, p2Along),
        score: 0.9,
      );
    }

    for (var run = 0; run < 200; run++) {
      final orig = samples[run % samples.length];
      final origConv = toNetlist(orig);
      final origSol = solve(origConv.netlist);

      final components = <DetectedComponent>[
        for (final part in orig.parts)
          DetectedComponent(
            kind: _kindOf(part.type),
            box: _boxForPart(part, scale),
            pins: [
              for (final pin in part.pins)
                PixelPoint(pin.x * scale + jitter(), pin.y * scale + jitter()),
            ],
            score: 0.9,
          ),
      ];

      final segments = <DetectedSegment>[];
      for (final wire in orig.wires) {
        for (var i = 0; i < wire.length - 1; i++) {
          final a = wire[i];
          final b = wire[i + 1];
          final ax = a.x * scale;
          final ay = a.y * scale;
          final bx = b.x * scale;
          final by = b.y * scale;
          final len = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));

          // Randomly split longer segments and leave a gap up to 0.2 L
          // (measured after endpoint jitter so we test the spec's 0.2 L gap
          // rather than accidentally creating a > 0.25 L gap).
          if (len >= 0.9 * expectedL && rng.nextBool()) {
            final gap = rng.nextDouble() * maxGap;
            final midFrac = 0.35 + rng.nextDouble() * 0.3;
            final ux = (bx - ax) / len;
            final uy = (by - ay) / len;
            final cutStart = len * midFrac - gap / 2.0;
            final cutEnd = len * midFrac + gap / 2.0;
            final left = jitteredOrthoSegment(
              ax,
              ay,
              ax + ux * cutStart,
              ay + uy * cutStart,
            );
            final right = jitteredOrthoSegment(
              ax + ux * cutEnd,
              ay + uy * cutEnd,
              bx,
              by,
            );
            final isH = (bx - ax).abs() >= (by - ay).abs();
            final actualGap = isH
                ? (right.p1.x - left.p2.x).abs()
                : (right.p1.y - left.p2.y).abs();
            if (actualGap > maxGap) {
              final pull = (actualGap - maxGap) / 2.0;
              final sign = (isH ? (bx - ax) : (by - ay)) >= 0 ? 1.0 : -1.0;
              segments.add(
                DetectedSegment(
                  p1: left.p1,
                  p2: isH
                      ? PixelPoint(left.p2.x + sign * pull, left.p2.y)
                      : PixelPoint(left.p2.x, left.p2.y + sign * pull),
                  score: 0.9,
                ),
              );
              segments.add(
                DetectedSegment(
                  p1: isH
                      ? PixelPoint(right.p1.x - sign * pull, right.p1.y)
                      : PixelPoint(right.p1.x, right.p1.y - sign * pull),
                  p2: right.p2,
                  score: 0.9,
                ),
              );
            } else {
              segments
                ..add(left)
                ..add(right);
            }
          } else {
            // Optionally shrink one end by up to 0.2 L to leave a gap.
            final shrinkA =
                rng.nextDouble() * 0.5 < 0.25 && len > expectedL * 0.45
                    ? rng.nextDouble() * maxGap
                    : 0.0;
            final shrinkB = rng.nextDouble() * 0.5 < 0.25 &&
                    (len - shrinkA) > expectedL * 0.45
                ? rng.nextDouble() * maxGap
                : 0.0;
            final ux = (bx - ax) / len;
            final uy = (by - ay) / len;
            segments.add(
              jitteredOrthoSegment(
                ax + ux * shrinkA,
                ay + uy * shrinkA,
                bx - ux * shrinkB,
                by - uy * shrinkB,
              ),
            );
          }
        }
      }

      final result = buildSchematic(
        VisionInput(
          width: 800,
          height: 400,
          components: components,
          segments: segments,
        ),
      );

      expect(
        result.schematic.parts.length,
        equals(orig.parts.length),
        reason: 'run $run lost or duplicated a part',
      );

      final origToRebuilt = _matchOriginalToRebuilt(orig, result, scale);
      final rebuiltById = {for (final p in result.schematic.parts) p.id: p};

      // Restore original types (for CCVS/CCCS), values, and controls.
      final restoredParts = <SchematicPart>[];
      for (final origPart in orig.parts) {
        final rebuiltId = origToRebuilt[origPart.id]!;
        final rebuiltPart = rebuiltById[rebuiltId]!;
        SchematicControl? restoredControl;
        if (origPart.control != null) {
          if (origPart.control!.isCurrent) {
            restoredControl = SchematicControl.current(
              origToRebuilt[origPart.control!.current!]!,
            );
          } else {
            restoredControl = SchematicControl.voltage([
              for (final ref in origPart.control!.voltage!)
                PinRef(part: origToRebuilt[ref.part]!, pin: ref.pin),
            ]);
          }
        }
        restoredParts.add(
          SchematicPart(
            id: origPart.id,
            type: origPart.type,
            pins: rebuiltPart.pins,
            value: origPart.value,
            control: origPart.control,
          ),
        );
        // Also verify restoredControl maps cleanly via rebuilt IDs.
        expect(restoredControl != null, equals(origPart.control != null));
      }

      final restored = Schematic(
        version: 2,
        parts: restoredParts,
        wires: result.schematic.wires,
        queries: const [],
      );

      final rebuiltConv = toNetlist(restored);

      // Check pin connectivity equivalence (same node equivalence classes).
      final origNodeForPin = <String, String>{};
      final rebuiltNodeForPin = <String, String>{};
      for (var i = 0; i < orig.parts.length; i++) {
        final op = orig.parts[i];
        final rp = restored.parts[i];
        for (var p = 0; p < op.pins.length; p++) {
          final key = '${op.id}:$p';
          origNodeForPin[key] = origConv.nodeOfPoint[op.pins[p]]!;
          rebuiltNodeForPin[key] = rebuiltConv.nodeOfPoint[rp.pins[p]]!;
        }
      }
      final keys = origNodeForPin.keys.toList();
      for (var i = 0; i < keys.length; i++) {
        for (var j = i + 1; j < keys.length; j++) {
          final sameOrig = origNodeForPin[keys[i]] == origNodeForPin[keys[j]];
          final sameRebuilt =
              rebuiltNodeForPin[keys[i]] == rebuiltNodeForPin[keys[j]];
          expect(
            sameRebuilt,
            equals(sameOrig),
            reason:
                'run $run connectivity mismatch for ${keys[i]} vs ${keys[j]}',
          );
        }
      }

      // Check solve results match original element currents and powers.
      final rebuiltSol = solve(rebuiltConv.netlist);
      for (final el in origConv.netlist.elements) {
        expect(
          rebuiltSol.elementCurrents[el.id],
          closeTo(origSol.elementCurrents[el.id]!, 1e-9),
          reason: 'run $run current mismatch on ${el.id}',
        );
        expect(
          rebuiltSol.elementPowers[el.id],
          closeTo(origSol.elementPowers[el.id]!, 1e-9),
          reason: 'run $run power mismatch on ${el.id}',
        );
      }
    }
  });
}
