import 'dart:convert';
import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';
import 'package:test/test.dart';

const double _tol = 1e-9;

Matcher closeToComplex(Complex expected, [double tol = _tol]) => allOf(
      isA<Complex>(),
      predicate<Complex>(
        (z) => (z.re - expected.re).abs() <= tol && (z.im - expected.im).abs() <= tol,
        'is within $tol of $expected',
      ),
    );

Complex _totalComplexPower(AcSolution sol) =>
    sol.elementPowers.values.fold<Complex>(Complex.zero, (s, p) => s + p);

void main() {
  group('Complex arithmetic and Smith division', () {
    test('handles basic operations, polar, conjugate, abs, arg', () {
      const a = Complex(3, 4);
      const b = Complex(1, -2);
      expect(a.abs, closeTo(5.0, _tol));
      expect(a.arg, closeTo(math.atan2(4, 3), _tol));
      expect(a.conjugate, equals(const Complex(3, -4)));
      expect(a + b, equals(const Complex(4, 2)));
      expect(a - b, equals(const Complex(2, 6)));
      expect(a * b, equals(const Complex(11, -2)));
      expect(a / b, closeToComplex(const Complex(-1, 2)));
      expect(
        Complex.fromPolar(2.0, math.pi / 2),
        closeToComplex(const Complex(0, 2)),
      );
    });

    test('Smith division avoids overflow for huge operands', () {
      const huge = Complex(1e200, 1e200);
      expect(huge / huge, closeToComplex(Complex.one));
      const hugeIm = Complex(1e200, 2e200);
      expect(hugeIm / hugeIm, closeToComplex(Complex.one));
    });
  });

  group('AC acceptance table', () {
    test('RC divider ω=1000: v2 = 5 - 5j', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 10, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 1000),
          Element(id: 'C1', type: ElementType.c, nodes: const ['2', '0'], value: 1e-6),
        ],
      );
      final sol = solveAc(n);
      expect(sol.nodeVoltages['2'], closeToComplex(const Complex(5, -5)));
      expect(_totalComplexPower(sol), closeToComplex(Complex.zero));
    });

    test('RL circuit ω=1: I(R1)=1.2-1.6j, S(R1)=6, S(L1)=8j, S(V1)=-6-8j', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 1, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 10, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 3),
          Element(id: 'L1', type: ElementType.l, nodes: const ['2', '0'], value: 4),
        ],
      );
      final sol = solveAc(n);
      expect(sol.elementCurrents['R1'], closeToComplex(const Complex(1.2, -1.6)));
      expect(sol.elementPowers['R1'], closeToComplex(const Complex(6, 0)));
      expect(sol.elementPowers['L1'], closeToComplex(const Complex(0, 8)));
      expect(sol.elementPowers['V1'], closeToComplex(const Complex(-6, -8)));
      expect(_totalComplexPower(sol), closeToComplex(Complex.zero));
    });

    test('RLC series resonance ω=2: I=1, V(L1)=2j, V(C1)=-2j', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 2, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 10, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 10),
          Element(id: 'L1', type: ElementType.l, nodes: const ['2', '3'], value: 1),
          Element(id: 'C1', type: ElementType.c, nodes: const ['3', '0'], value: 0.25),
        ],
      );
      final sol = solveAc(n);
      expect(sol.elementCurrents['R1'], closeToComplex(Complex.one));
      expect(
        sol.nodeVoltages['2']! - sol.nodeVoltages['3']!,
        closeToComplex(const Complex(0, 2)),
      );
      expect(sol.nodeVoltages['3'], closeToComplex(const Complex(0, -2)));
      expect(_totalComplexPower(sol), closeToComplex(Complex.zero));
    });

    test('ideal LC resonance throws SingularCircuit', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 2, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 10, phaseDeg: 0),
          ),
          Element(id: 'L1', type: ElementType.l, nodes: const ['1', '2'], value: 1),
          Element(id: 'C1', type: ElementType.c, nodes: const ['2', '0'], value: 0.25),
        ],
      );
      expect(() => solveAc(n), throwsA(isA<SingularCircuit>()));
    });

    test('AC current source I1=2∠90 (0,1); R1=5 (1,0): v1 = 10j', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 1, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'I1',
            type: ElementType.i,
            nodes: const ['0', '1'],
            value: 0,
            ac: AcSource(amplitude: 2, phaseDeg: 90),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '0'], value: 5),
        ],
      );
      final sol = solveAc(n);
      expect(sol.nodeVoltages['1'], closeToComplex(const Complex(0, 10)));
    });

    test('frequency in Hz: f=50 Hz, L=1/(2π·50)', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 50, unit: AcFrequencyUnit.hz),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 1, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 1),
          Element(
            id: 'L1',
            type: ElementType.l,
            nodes: const ['2', '0'],
            value: 1.0 / (2.0 * math.pi * 50.0),
          ),
        ],
      );
      final sol = solveAc(n);
      expect(sol.elementCurrents['R1'], closeToComplex(const Complex(0.5, -0.5)));
    });

    test('active RC low-pass filter ω=1000: v3 = -5 + 5j, total S = 0, no warning', () {
      Netlist filter({bool swap = false}) => Netlist(
            ground: '0',
            acFrequency:
                AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec),
            elements: [
              Element(
                id: 'V1',
                type: ElementType.v,
                nodes: const ['1', '0'],
                value: 0,
                ac: AcSource(amplitude: 1, phaseDeg: 0),
              ),
              Element(
                id: 'R1',
                type: ElementType.r,
                nodes: const ['1', '2'],
                value: 1000,
              ),
              Element(
                id: 'RF',
                type: ElementType.r,
                nodes: const ['2', '3'],
                value: 10000,
              ),
              Element(
                id: 'CF',
                type: ElementType.c,
                nodes: const ['2', '3'],
                value: 1e-7,
              ),
              Element(
                id: 'U1',
                type: ElementType.opamp,
                nodes: swap ? const ['2', '0', '3'] : const ['0', '2', '3'],
                value: 0,
              ),
            ],
          );

      final n = filter();
      final sol = solveAc(n);
      expect(sol.nodeVoltages['3'], closeToComplex(const Complex(-5, 5)));
      expect(_totalComplexPower(sol), closeToComplex(Complex.zero));
      expect(circuitWarnings(n), isEmpty);

      // Swapped inp/inn triggers PositiveFeedback warning.
      expect(
        circuitWarnings(filter(swap: true)),
        equals(const [PositiveFeedback('U1')]),
      );
    });

    test('AC Thevenin on RC divider port (2,0)', () {
      final n = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 10, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 1000),
          Element(id: 'C1', type: ElementType.c, nodes: const ['2', '0'], value: 1e-6),
        ],
        queries: [
          NetlistTheveninQuery(const ['2', '0']),
          NetlistNortonQuery(const ['2', '0']),
        ],
      );
      final res = theveninAc(n, plus: '2', minus: '0');
      expect(res.vth, closeToComplex(const Complex(5, -5)));
      expect(res.isc, closeToComplex(const Complex(0.01, 0)));
      expect(res.zth, closeToComplex(const Complex(500, -500)));
      expect(res.zLoad, closeToComplex(const Complex(500, 500)));
      expect(res.pMax, closeTo(0.0125, _tol));

      final answers = answerAc(n);
      expect(answers.length, 2);
      expect((answers[0] as AcTheveninAnswer).vth, closeToComplex(const Complex(5, -5)));
      expect((answers[1] as AcNortonAnswer).zth, closeToComplex(const Complex(500, -500)));
    });
  });

  group('DC C/L acceptance table and Thevenin CapacitorCutset', () {
    test('DC steady state with capacitor: v2=10, i=0', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: const ['1', '0'], value: 10),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 1000),
          Element(id: 'C1', type: ElementType.c, nodes: const ['2', '0'], value: 1e-6),
        ],
      );
      final sol = solve(n);
      expect(sol.nodeVoltages['2'], closeTo(10.0, _tol));
      expect(sol.elementCurrents['C1'], closeTo(0.0, _tol));
    });

    test('DC steady state with inductor: v2=0, I(L1)=2', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: const ['1', '0'], value: 10),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 5),
          Element(id: 'L1', type: ElementType.l, nodes: const ['2', '0'], value: 1),
        ],
      );
      final sol = solve(n);
      expect(sol.nodeVoltages['2'], closeTo(0.0, _tol));
      expect(sol.elementCurrents['L1'], closeTo(2.0, _tol));
    });

    test('DC CapacitorCutset', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: const ['1', '0'], value: 10),
          Element(id: 'C1', type: ElementType.c, nodes: const ['1', '2'], value: 1e-6),
          Element(id: 'C2', type: ElementType.c, nodes: const ['2', '0'], value: 1e-6),
        ],
      );
      expect(() => solve(n), throwsA(isA<CapacitorCutset>()));
    });

    test('DC VoltageSourceLoop with inductor', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: const ['1', '0'], value: 10),
          Element(id: 'L1', type: ElementType.l, nodes: const ['1', '0'], value: 1),
        ],
      );
      expect(() => solve(n), throwsA(isA<VoltageSourceLoop>()));
    });

    test('DC Thevenin returns null when auxiliary circuit hits CapacitorCutset', () {
      final n = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: const ['1', '0'], value: 10),
          Element(id: 'C1', type: ElementType.c, nodes: const ['1', '2'], value: 1e-6),
          Element(id: 'RL', type: ElementType.r, nodes: const ['2', '0'], value: 1000),
        ],
      );
      final res = thevenin(n, plus: '2', minus: '0', exclude: const {'RL'});
      // openCircuit hits CapacitorCutset -> vth is null; shortCircuit solves (Isc = 0).
      expect(res.vth, isNull);
      expect(res.isc, closeTo(0.0, _tol));
    });
  });

  group('Equivalence, JSON v2/v3, equality, and errors', () {
    test('resistive circuit with dependent source and op-amp: Re(S_ac) = 0.5 * P_dc', () {
      Netlist build({required bool ac}) => Netlist(
            ground: '0',
            acFrequency: ac
                ? AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec)
                : null,
            elements: [
              Element(
                id: 'V1',
                type: ElementType.v,
                nodes: const ['1', '0'],
                value: ac ? 0 : 2,
                ac: ac ? AcSource(amplitude: 2, phaseDeg: 0) : null,
              ),
              Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 1000),
              Element(id: 'RF', type: ElementType.r, nodes: const ['2', '3'], value: 2000),
              Element(
                id: 'U1',
                type: ElementType.opamp,
                nodes: const ['0', '2', '3'],
                value: 0,
              ),
              Element(
                id: 'E1',
                type: ElementType.vcvs,
                nodes: const ['4', '0'],
                value: 0.5,
                control: Control.voltage(const ['3', '0']),
              ),
              Element(id: 'RL', type: ElementType.r, nodes: const ['4', '0'], value: 1000),
            ],
          );

      final dc = solve(build(ac: false));
      final ac = solveAc(build(ac: true));

      for (final node in dc.nodeVoltages.keys) {
        expect(ac.nodeVoltages[node]!.re, closeTo(dc.nodeVoltages[node]!, _tol));
        expect(ac.nodeVoltages[node]!.im, closeTo(0.0, _tol));
      }
      for (final id in dc.elementCurrents.keys) {
        expect(ac.elementCurrents[id]!.re, closeTo(dc.elementCurrents[id]!, _tol));
        expect(ac.elementCurrents[id]!.im, closeTo(0.0, _tol));
        expect(ac.elementPowers[id]!.re, closeTo(0.5 * dc.elementPowers[id]!, _tol));
        expect(ac.elementPowers[id]!.im, closeTo(0.0, _tol));
      }
    });

    test('JSON round-trips (v2 and v3), v1 rejection, equality, and toNetlist', () {
      final acFreq = AcFrequency(value: 50, unit: AcFrequencyUnit.hz);
      final acSrc = AcSource(amplitude: 10, phaseDeg: 30);

      final sAc = Schematic(
        acFrequency: acFreq,
        parts: [
          SchematicPart(
            id: 'V1',
            type: PartType.v,
            pins: const [GridPoint(0, 0), GridPoint(0, 2)],
            ac: acSrc,
          ),
          SchematicPart(
            id: 'C1',
            type: PartType.c,
            pins: const [GridPoint(0, 0), GridPoint(2, 0)],
            value: 1e-6,
          ),
          SchematicPart(
            id: 'G',
            type: PartType.gnd,
            pins: const [GridPoint(0, 2)],
          ),
        ],
        wires: const [
          [GridPoint(2, 0), GridPoint(2, 2), GridPoint(0, 2)],
        ],
      );
      expect(sAc.version, 3);
      expect(sAc.missingValueIds, isEmpty);
      expect(sAc.parts.first.isMissingValue, isFalse);

      final rt = Schematic.fromJson(jsonDecode(jsonEncode(sAc.toJson())));
      expect(rt, equals(sAc));
      expect(rt.version, 3);

      final netlist = toNetlist(sAc).netlist;
      expect(netlist.version, 3);
      expect(netlist.acFrequency, equals(acFreq));
      expect(netlist.elements.first.ac, equals(acSrc));
      expect(netlist.elements.first.toJson().containsKey('value'), isFalse);

      // Equality differs when ac or acFrequency changes.
      final sDiffFreq = Schematic(
        acFrequency: AcFrequency(value: 60, unit: AcFrequencyUnit.hz),
        parts: sAc.parts,
        wires: sAc.wires,
      );
      expect(sDiffFreq, isNot(equals(sAc)));
      expect(
        AcSource(amplitude: 10, phaseDeg: 30),
        isNot(equals(AcSource(amplitude: 10, phaseDeg: 45))),
      );

      // v1 rejects acFrequency and ac.
      expect(
        () => Schematic.fromJson({
          'version': 1,
          'acFrequency': {'value': 50, 'unit': 'Hz'},
          'parts': <Object?>[],
          'wires': <Object?>[],
        }),
        throwsFormatException,
      );
      expect(
        () => Netlist.fromJson({
          'version': 1,
          'ground': '0',
          'elements': [
            {
              'id': 'V1',
              'type': 'V',
              'nodes': ['1', '0'],
              'ac': {'amplitude': 1, 'phaseDeg': 0},
            },
          ],
        }),
        throwsFormatException,
      );
    });

    test('new error types and explain ReactiveExplainNotSupported', () {
      final acNoFreq = Netlist(
        ground: '0',
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 1, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '0'], value: 10),
        ],
      );
      expect(() => solve(acNoFreq), throwsA(isA<AcCircuit>()));
      expect(() => solveAc(acNoFreq), throwsA(isA<MissingFrequency>()));
      expect(() => explain(acNoFreq), throwsA(isA<AcCircuit>()));
      expect(() => explainAc(acNoFreq), throwsA(isA<MissingFrequency>()));

      final dcOnly = Netlist(
        ground: '0',
        elements: [
          Element(id: 'V1', type: ElementType.v, nodes: const ['1', '0'], value: 10),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '0'], value: 10),
        ],
      );
      expect(() => solveAc(dcOnly), throwsA(isA<NoAcSource>()));

      final mixed = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 1, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 1, phaseDeg: 0),
          ),
          Element(id: 'V2', type: ElementType.v, nodes: const ['2', '0'], value: 5),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 10),
        ],
      );
      expect(() => solveAc(mixed), throwsA(isA<MixedSources>()));

      final validReactive = Netlist(
        ground: '0',
        acFrequency: AcFrequency(value: 1000, unit: AcFrequencyUnit.radPerSec),
        elements: [
          Element(
            id: 'V1',
            type: ElementType.v,
            nodes: const ['1', '0'],
            value: 0,
            ac: AcSource(amplitude: 10, phaseDeg: 0),
          ),
          Element(id: 'R1', type: ElementType.r, nodes: const ['1', '2'], value: 1000),
          Element(id: 'C1', type: ElementType.c, nodes: const ['2', '0'], value: 1e-6),
        ],
      );
      expect(
        () => explain(validReactive),
        throwsA(isA<AcCircuit>()),
      );
      expect(explainAc(validReactive).steps, isNotEmpty);
    });
  });
}
