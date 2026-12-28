import 'json_helpers.dart';

class Solution {
  Solution({
    required Map<String, double> nodeVoltages,
    required Map<String, double> elementCurrents,
    required Map<String, double> elementPowers,
  })  : nodeVoltages = Map<String, double>.unmodifiable(
          validateFiniteDoubleMap(nodeVoltages, 'nodeVoltages'),
        ),
        elementCurrents = Map<String, double>.unmodifiable(
          validateFiniteDoubleMap(elementCurrents, 'elementCurrents'),
        ),
        elementPowers = Map<String, double>.unmodifiable(
          validateFiniteDoubleMap(elementPowers, 'elementPowers'),
        );

  factory Solution.fromJson(Object? json) {
    final map = requireMap(json, 'solution');
    return Solution(
      nodeVoltages: requireFiniteDoubleMap(
        requireField(map, 'nodeVoltages'),
        'nodeVoltages',
      ),
      elementCurrents: requireFiniteDoubleMap(
        requireField(map, 'elementCurrents'),
        'elementCurrents',
      ),
      elementPowers: requireFiniteDoubleMap(
        requireField(map, 'elementPowers'),
        'elementPowers',
      ),
    );
  }

  final Map<String, double> nodeVoltages;
  final Map<String, double> elementCurrents;
  final Map<String, double> elementPowers;

  Map<String, Object?> toJson() => {
        'nodeVoltages': Map<String, double>.from(nodeVoltages),
        'elementCurrents': Map<String, double>.from(elementCurrents),
        'elementPowers': Map<String, double>.from(elementPowers),
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is Solution &&
        mapEquals(other.nodeVoltages, nodeVoltages) &&
        mapEquals(other.elementCurrents, elementCurrents) &&
        mapEquals(other.elementPowers, elementPowers);
  }

  @override
  int get hashCode => Object.hash(
        Object.hashAllUnordered(
          nodeVoltages.entries.map((e) => Object.hash(e.key, e.value)),
        ),
        Object.hashAllUnordered(
          elementCurrents.entries.map((e) => Object.hash(e.key, e.value)),
        ),
        Object.hashAllUnordered(
          elementPowers.entries.map((e) => Object.hash(e.key, e.value)),
        ),
      );

  @override
  String toString() => 'Solution(nodeVoltages: $nodeVoltages, '
      'elementCurrents: $elementCurrents, elementPowers: $elementPowers)';
}
