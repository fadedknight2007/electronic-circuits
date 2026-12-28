import 'dart:convert';
import 'dart:io';

import 'package:circuit_core/circuit_core.dart';
import 'package:test/test.dart';

Matcher throwsFormatExceptionNaming(String field) => throwsA(
      isA<FormatException>()
          .having((e) => e.message, 'message', contains(field)),
    );

void main() {
  group('Solution JSON round-trip', () {
    test('round-trips fixture', () {
      final raw = File('test/fixtures/solution_sample.json').readAsStringSync();
      final decodedJson = jsonDecode(raw) as Map<String, dynamic>;

      final solution = Solution.fromJson(decodedJson);
      expect(solution.nodeVoltages['0'], 0.0);
      expect(solution.nodeVoltages['1'], 10.0);
      expect(solution.elementCurrents['V1'], -0.002);
      expect(solution.elementPowers['R2'], 0.012);

      final reencoded = jsonEncode(solution.toJson());
      final roundTripped = Solution.fromJson(jsonDecode(reencoded));
      expect(roundTripped, equals(solution));
      expect(roundTripped.toJson(), equals(solution.toJson()));
    });

    test('round-trips empty maps and converts ints to doubles', () {
      final empty = Solution.fromJson({
        'nodeVoltages': <String, Object?>{},
        'elementCurrents': <String, Object?>{},
        'elementPowers': <String, Object?>{},
      });
      expect(empty.nodeVoltages, isEmpty);
      expect(empty.elementCurrents, isEmpty);
      expect(empty.elementPowers, isEmpty);

      final withInts = Solution.fromJson({
        'nodeVoltages': {'0': 0, '1': 5},
        'elementCurrents': {'R1': 1},
        'elementPowers': {'R1': 5},
      });
      expect(withInts.nodeVoltages['1'], 5.0);
      expect(
        withInts.toJson(),
        equals({
          'nodeVoltages': {'0': 0.0, '1': 5.0},
          'elementCurrents': {'R1': 1.0},
          'elementPowers': {'R1': 5.0},
        }),
      );
      expect(Solution.fromJson(withInts.toJson()), equals(withInts));
    });
  });

  group('Solution validation errors', () {
    Map<String, Object?> validSolution() => {
          'nodeVoltages': {'0': 0.0},
          'elementCurrents': {'R1': 1.0},
          'elementPowers': {'R1': 1.0},
        };

    test('rejects missing fields', () {
      for (final field in [
        'nodeVoltages',
        'elementCurrents',
        'elementPowers',
      ]) {
        final json = validSolution()..remove(field);
        expect(
          () => Solution.fromJson(json),
          throwsFormatExceptionNaming(field),
        );
      }
    });

    test('rejects non-map field values', () {
      final json = validSolution()..['nodeVoltages'] = <Object?>[];
      expect(
        () => Solution.fromJson(json),
        throwsFormatExceptionNaming('nodeVoltages'),
      );
    });

    test('rejects non-finite and non-numeric entries', () {
      for (final badValue in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
        '5',
      ]) {
        final json = validSolution()..['elementCurrents'] = {'R1': badValue};
        expect(
          () => Solution.fromJson(json),
          throwsFormatExceptionNaming('elementCurrents'),
        );
      }
    });

    test('rejects empty keys', () {
      final json = validSolution()..['elementPowers'] = {'': 1.0};
      expect(
        () => Solution.fromJson(json),
        throwsFormatExceptionNaming('elementPowers'),
      );
    });
  });
}
