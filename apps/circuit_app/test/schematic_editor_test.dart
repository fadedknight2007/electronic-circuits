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

  test('null part values surface MissingValue listing all missing parts', () {
    var s = SchematicEditor.empty();
    s = SchematicEditor.addPart(
      s,
      type: PartType.v,
      pins: const [GridPoint(0, 0), GridPoint(0, 2)],
      allowNullValue: true,
    ).schematic;
    s = SchematicEditor.addPart(
      s,
      type: PartType.r,
      pins: const [GridPoint(0, 0), GridPoint(2, 0)],
      allowNullValue: true,
    ).schematic;
    s = SchematicEditor.addPart(
      s,
      type: PartType.gnd,
      pins: const [GridPoint(0, 2)],
    ).schematic;

    final result = CircuitAnalysisResult.analyze(s);
    expect(result.isValid, isFalse);
    expect(result.involvedIds, equals(['V1', 'R1']));
    expect(result.errorTitle, 'مقدار المان‌ها وارد نشده است');
  });

  test('analyzeDeletion and removePartCascade clean up controls and queries', () {
    final s = Schematic(
      version: 2,
      parts: [
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(0, 0), GridPoint(2, 0)],
          value: 100,
        ),
        SchematicPart(
          id: 'E1',
          type: PartType.vcvs,
          pins: const [GridPoint(4, 0), GridPoint(4, 2)],
          value: 2,
          control: SchematicControl.voltage([
            PinRef(part: 'R1', pin: 'a'),
            PinRef(part: 'R1', pin: 'b'),
          ]),
        ),
        SchematicPart(
          id: 'G1',
          type: PartType.gnd,
          pins: const [GridPoint(0, 2)],
        ),
      ],
      wires: const [],
      queries: [
        SchematicVoltageQuery([
          PinRef(part: 'R1', pin: 'b'),
          PinRef(part: 'G1', pin: 'g'),
        ]),
        SchematicCurrentQuery('R1'),
      ],
    );

    final impact = SchematicEditor.analyzeDeletion(s, 'R1');
    expect(impact.hasReferences, isTrue);
    expect(impact.dependentPartIds, equals(['E1']));
    expect(impact.affectedQueries.length, 2);

    final cleaned = SchematicEditor.removePartCascade(s, 'R1');
    expect(cleaned.parts.map((p) => p.id).toList(), equals(['G1']));
    expect(cleaned.queries, isEmpty);
  });

  test('query CRUD helpers add, update, remove, and replace immutably', () {
    var s = Schematic(
      version: 2,
      parts: [
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(0, 0), GridPoint(2, 0)],
          value: 1000,
        ),
        SchematicPart(
          id: 'G1',
          type: PartType.gnd,
          pins: const [GridPoint(2, 0)],
        ),
      ],
      wires: const [],
    );
    final q1 = SchematicCurrentQuery('R1');
    final q2 = SchematicPowerQuery('R1');
    final q3 = SchematicVoltageQuery([
      PinRef(part: 'R1', pin: 'a'),
      PinRef(part: 'G1', pin: 'g'),
    ]);

    s = SchematicEditor.addQuery(s, q1);
    expect(s.queries, equals([q1]));

    s = SchematicEditor.addQuery(s, q2);
    expect(s.queries, equals([q1, q2]));

    s = SchematicEditor.updateQueryAt(s, 1, q3);
    expect(s.queries, equals([q1, q3]));

    // Out-of-bounds update/remove are safe no-ops
    expect(SchematicEditor.updateQueryAt(s, 5, q2).queries, equals([q1, q3]));
    expect(SchematicEditor.removeQueryAt(s, -1).queries, equals([q1, q3]));

    s = SchematicEditor.removeQueryAt(s, 0);
    expect(s.queries, equals([q3]));

    s = SchematicEditor.replaceQueries(s, [q2, q1]);
    expect(s.queries, equals([q2, q1]));
  });
}
