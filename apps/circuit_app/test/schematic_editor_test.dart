import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/state/schematic_editor.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('builds a valid circuit step by step and live-solves it', () {
    var s = SchematicEditor.empty();

    // Missing ground / empty circuit reports Persian error
    final emptyAnalysis = CircuitAnalysisResult.analyze(s);
    expect(emptyAnalysis.isValid, isFalse);

    // Place V1 (10 V), R1 (1 kΩ), GND, and wires
    final vRes = SchematicEditor.addPart(
      s,
      type: PartType.v,
      pins: const [GridPoint(1, 1), GridPoint(1, 3)],
      value: 10,
    );
    s = vRes.schematic;

    final rRes = SchematicEditor.addPart(
      s,
      type: PartType.r,
      pins: const [GridPoint(4, 1), GridPoint(4, 3)],
      value: 1000,
    );
    s = rRes.schematic;

    // Without ground yet -> error
    final noGnd = CircuitAnalysisResult.analyze(s);
    expect(noGnd.isValid, isFalse);

    final gRes = SchematicEditor.addPart(
      s,
      type: PartType.gnd,
      pins: const [GridPoint(1, 3)],
    );
    s = gRes.schematic;

    s = SchematicEditor.addWire(s, const [GridPoint(1, 1), GridPoint(4, 1)]);
    s = SchematicEditor.addWire(s, const [GridPoint(1, 3), GridPoint(4, 3)]);

    final solved = CircuitAnalysisResult.analyze(s);
    expect(solved.isValid, isTrue);
    expect(solved.solution!.elementCurrents[rRes.part.id], closeTo(0.01, 1e-9));
    expect(solved.isPowerBalanced, isTrue);

    // Update R1 to 2 kΩ and confirm live re-solve
    final updatedR = SchematicPart(
      id: rRes.part.id,
      type: PartType.r,
      pins: rRes.part.pins,
      value: 2000,
    );
    s = SchematicEditor.updatePart(s, updatedR);
    final resolved = CircuitAnalysisResult.analyze(s);
    expect(resolved.solution!.elementCurrents[rRes.part.id], closeTo(0.005, 1e-9));

    // Swap V1 pins -> voltage/current flips sign
    s = SchematicEditor.swapPartPins(s, vRes.part.id);
    final flipped = CircuitAnalysisResult.analyze(s);
    expect(flipped.solution!.elementCurrents[rRes.part.id], closeTo(-0.005, 1e-9));

    // JSON round-trip preserves exact schematic
    final jsonText = SchematicEditor.toPrettyJson(s);
    final restored = SchematicEditor.fromJsonString(jsonText);
    expect(restored, equals(s));
  });

  test('prevents deleting an element referenced by CCCS', () {
    var s = SchematicEditor.empty();
    final rRes = SchematicEditor.addPart(
      s,
      type: PartType.r,
      pins: const [GridPoint(0, 0), GridPoint(2, 0)],
    );
    s = rRes.schematic;

    final fRes = SchematicEditor.addPart(
      s,
      type: PartType.cccs,
      pins: const [GridPoint(4, 0), GridPoint(4, 2)],
      control: SchematicControl.current(rRes.part.id),
    );
    s = fRes.schematic;

    expect(
      () => SchematicEditor.removePart(s, rRes.part.id),
      throwsA(isA<FormatException>()),
    );

    // Removing the dependent source first allows deleting R1
    s = SchematicEditor.removePart(s, fRes.part.id);
    s = SchematicEditor.removePart(s, rRes.part.id);
    expect(s.parts, isEmpty);
  });

  test('prevents adding CCCS/CCVS when no reference element exists', () {
    final s = SchematicEditor.empty();
    expect(
      () => SchematicEditor.addPart(
        s,
        type: PartType.cccs,
        pins: const [GridPoint(0, 0), GridPoint(0, 2)],
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('unique ID generator avoids collisions across GND and VCCS', () {
    var s = SchematicEditor.empty();
    s = SchematicEditor.addPart(
      s,
      type: PartType.gnd,
      pins: const [GridPoint(0, 0)],
    ).schematic;
    final vccs = SchematicEditor.addPart(
      s,
      type: PartType.vccs,
      pins: const [GridPoint(2, 0), GridPoint(2, 2)],
    );
    expect(vccs.part.id, isNot(equals('GND1')));
    expect(vccs.part.id, 'G1');
  });
}
