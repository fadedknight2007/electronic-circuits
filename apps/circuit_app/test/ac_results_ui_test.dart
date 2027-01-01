import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/state/schematic_editor.dart';
import 'package:circuit_app/state/what_if.dart';
import 'package:circuit_app/theme/app_theme.dart';
import 'package:circuit_app/utils/equation_formatter.dart';
import 'package:circuit_app/utils/multimeter.dart';
import 'package:circuit_app/utils/wire_currents.dart';
import 'package:circuit_app/widgets/ask_panel.dart';
import 'package:circuit_app/widgets/multimeter_card.dart';
import 'package:circuit_app/widgets/results_panel.dart';
import 'package:circuit_app/widgets/schematic_canvas.dart';
import 'package:circuit_app/widgets/what_if_sheet.dart';
import 'package:circuit_core/circuit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Schematic _sample(String id) =>
    sampleCircuits.firstWhere((p) => p.id == id).schematic;

Widget _wrap(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: buildAppTheme(brightness),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  test('all 3 AC sample circuits solve to exact expected values', () {
    // 1. ac_rc_divider
    final rc = _sample('ac_rc_divider');
    final rcRes = CircuitAnalysisResult.analyze(rc);
    expect(rcRes.isValid, isTrue);
    expect(rcRes.mode, AnalysisMode.ac);
    expect(rcRes.positiveFeedbackIds, isEmpty);
    final rcSol = rcRes.acSolution!;
    final rcV2 = rcSol.nodeVoltages[rcRes.conversion!.nodeOfPoint[const GridPoint(7, 3)]!]!;
    expect(rcV2.re, closeTo(5.0, 1e-9));
    expect(rcV2.im, closeTo(-5.0, 1e-9));
    final rcI = rcSol.elementCurrents['R1']!;
    expect(rcI.re, closeTo(0.005, 1e-9));
    expect(rcI.im, closeTo(0.005, 1e-9));
    expect(rcSol.elementPowers['R1']!.re, closeTo(0.025, 1e-9));
    expect(rcSol.elementPowers['R1']!.im, closeTo(0.0, 1e-9));
    expect(rcSol.elementPowers['C1']!.re, closeTo(0.0, 1e-9));
    expect(rcSol.elementPowers['C1']!.im, closeTo(-0.025, 1e-9));
    expect(rcRes.totalComplexPower.re.abs(), lessThan(1e-9));
    expect(rcRes.totalComplexPower.im.abs(), lessThan(1e-9));

    // 2. ac_rlc_series
    final rlc = _sample('ac_rlc_series');
    final rlcRes = CircuitAnalysisResult.analyze(rlc);
    expect(rlcRes.isValid, isTrue);
    final rlcSol = rlcRes.acSolution!;
    expect(rlcSol.elementCurrents['R1']!.re, closeTo(1.0, 1e-9));
    expect(rlcSol.elementCurrents['R1']!.im, closeTo(0.0, 1e-9));
    expect(rlcSol.elementPowers['R1']!.re, closeTo(5.0, 1e-9));
    expect(rlcSol.elementPowers['L1']!.im, closeTo(1.0, 1e-9));
    expect(rlcSol.elementPowers['C1']!.im, closeTo(-1.0, 1e-9));
    expect(rlcRes.totalComplexPower.re.abs(), lessThan(1e-9));
    expect(rlcRes.totalComplexPower.im.abs(), lessThan(1e-9));

    // 3. ac_active_filter
    final af = _sample('ac_active_filter');
    final afRes = CircuitAnalysisResult.analyze(af);
    expect(afRes.isValid, isTrue);
    expect(afRes.positiveFeedbackIds, isEmpty);
    final afSol = afRes.acSolution!;
    final vOutNode = afRes.conversion!.nodeOfPoint[const GridPoint(8, 5)]!;
    expect(afSol.nodeVoltages[vOutNode]!.re, closeTo(-5.0, 1e-9));
    expect(afSol.nodeVoltages[vOutNode]!.im, closeTo(5.0, 1e-9));
    expect(afSol.elementCurrents['U1']!.re, closeTo(-0.001, 1e-9));
    expect(afSol.elementCurrents['U1']!.im, closeTo(0.0, 1e-9));
    expect(afSol.elementPowers['U1']!.re, closeTo(-0.0025, 1e-9));
    expect(afSol.elementPowers['U1']!.im, closeTo(0.0025, 1e-9));
    expect(afRes.totalComplexPower.re.abs(), lessThan(1e-9));
    expect(afRes.totalComplexPower.im.abs(), lessThan(1e-9));
  });

  test('pure reactive loads classify as PF = 0 leading/lagging, not neutral', () {
    final cCls = classifyAcPower(const Complex(0, -0.025));
    expect(cCls.isNeutral, isFalse);
    expect(cCls.pf, 0.0);
    expect(cCls.label, 'PF = 0 پیش‌فاز');

    final lCls = classifyAcPower(const Complex(0, 1.0));
    expect(lCls.isNeutral, isFalse);
    expect(lCls.pf, 0.0);
    expect(lCls.label, 'PF = 0 پس‌فاز');

    final srcCls = classifyAcPower(const Complex(-0.025, -0.025));
    expect(srcCls.isSource, isTrue);
    expect(srcCls.label, 'تولیدکننده');

    final zeroCls = classifyAcPower(Complex.zero);
    expect(zeroCls.isNeutral, isTrue);
    expect(zeroCls.label, 'خنثی');
  });

  test('computeComplexWireCurrents handles op-amp out and inp/inn exclusion', () {
    final af = _sample('ac_active_filter');
    final res = CircuitAnalysisResult.analyze(af);
    final cwc = computeComplexWireCurrents(
      schematic: af,
      conversion: res.conversion!,
      solution: res.acSolution!,
    );

    // U1.inp wire (6,6)-(6,8) and ground-rail segment (4,8)-(6,8) must carry
    // zero current and never map to U1 or V1 (groundHub carries implicit op-amp
    // supply return current).
    final inpSeg = cwc.currentForSegment(
      const GridPoint(6, 6),
      const GridPoint(6, 8),
    );
    expect(inpSeg, isNotNull);
    expect(inpSeg!.isZero, isTrue);
    expect(
      cwc.seriesElementForSegment(
        const GridPoint(6, 6),
        const GridPoint(6, 8),
      ),
      isNull,
    );
    expect(
      cwc.seriesElementForSegment(
        const GridPoint(4, 8),
        const GridPoint(6, 8),
      ),
      isNull,
    );

    // Wire directly on V1.b on the non-groundHub side still maps to V1.
    final v1bSeries = cwc.seriesElementForSegment(
      const GridPoint(1, 7),
      const GridPoint(1, 8),
    );
    expect(v1bSeries?.elementId, 'V1');

    // U1.out wire (8,5)-(9,5) must carry 1 mA and map to U1.
    final outSeries = cwc.seriesElementForSegment(
      const GridPoint(8, 5),
      const GridPoint(9, 5),
    );
    expect(outSeries?.elementId, 'U1');
    final outSeg = cwc.currentForSegment(
      const GridPoint(8, 5),
      const GridPoint(9, 5),
    );
    expect(outSeg, isNotNull);
    expect(outSeg!.current.abs, closeTo(0.001, 1e-9));
  });

  test('applyAcWhatIfOverrides keeps value null, phaseDeg, and acFrequency', () {
    final rc = _sample('ac_rc_divider');
    final updated = applyAcWhatIfOverrides(rc, {'V1': 20.0, 'C1': 2e-6});
    final v1 = updated.parts.firstWhere((p) => p.id == 'V1');
    expect(v1.value, isNull);
    expect(v1.ac!.amplitude, 20.0);
    expect(v1.ac!.phaseDeg, 0.0);
    expect(updated.acFrequency, rc.acFrequency);

    final badNeg = validateAcWhatIfInput(v1, '-5');
    expect(badNeg.error, isNotNull);
    final okZero = validateAcWhatIfInput(v1, '0');
    expect(okZero.error, isNull);
    expect(okZero.value, 0.0);
  });

  test('AC multimeter voltage and Thevenin preview match analytical values', () {
    final rc = _sample('ac_rc_divider');
    final res = CircuitAnalysisResult.analyze(rc);
    final vInfo = computeMultimeterAcVoltage(
      schematic: rc,
      conversion: res.conversion,
      acSolution: res.acSolution,
      redPin: PinRef(part: 'C1', pin: 'a'),
      blackPin: null,
    );
    expect(vInfo.error, isNull);
    expect(vInfo.voltage!.re, closeTo(5.0, 1e-9));
    expect(vInfo.voltage!.im, closeTo(-5.0, 1e-9));

    final th = solveTheveninAcPreview(
      schematic: rc,
      plus: PinRef(part: 'C1', pin: 'a'),
      minus: PinRef(part: 'GND', pin: 'g'),
      exclude: const ['C1'],
    );
    expect(th.result, isNotNull);
    expect(th.result!.vth!.re, closeTo(10.0, 1e-9));
    expect(th.result!.zth!.re, closeTo(1000.0, 1e-9));
    expect(th.result!.zth!.im, closeTo(0.0, 1e-9));
    expect(th.result!.pMax, closeTo(0.0125, 1e-9));
  });

  testWidgets('swapped ac_active_filter shows positive feedback warning in ResultsPanel', (
    tester,
  ) async {
    final base = _sample('ac_active_filter');
    final swapped = Schematic(
      version: base.version,
      acFrequency: base.acFrequency,
      parts: [
        for (final p in base.parts)
          if (p.id == 'U1')
            SchematicPart(
              id: p.id,
              type: p.type,
              pins: [p.pins[1], p.pins[0], p.pins[2]],
            )
          else
            p,
      ],
      wires: base.wires,
    );
    final res = CircuitAnalysisResult.analyze(swapped);
    expect(res.positiveFeedbackIds, contains('U1'));

    await tester.pumpWidget(
      _wrap(ResultsPanel(analysis: res, schematic: swapped)),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('positive_feedback_warning_card')),
      findsOneWidget,
    );
  });

  testWidgets('AskPanel renders AC Thevenin query with Z_L and P_max', (
    tester,
  ) async {
    final rc = SchematicEditor.addQuery(
      _sample('ac_rc_divider'),
      SchematicTheveninQuery(
        [
          PinRef(part: 'C1', pin: 'a'),
          PinRef(part: 'GND', pin: 'g'),
        ],
        exclude: const ['C1'],
      ),
    );
    final res = CircuitAnalysisResult.analyze(rc);
    expect(res.acQueryAnswers, hasLength(1));

    await tester.pumpWidget(_wrap(AskPanel(analysis: res, queryCount: 1)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Z_L = Z_th*'), findsOneWidget);
    expect(find.textContaining('P_max'), findsOneWidget);
  });

  testWidgets('AC ResultsPanel, MultimeterCard, WhatIfSheet, and canvas have no overflow at 360x740 (1.3x) and 1280x800', (
    tester,
  ) async {
    final rc = _sample('ac_rc_divider');
    final res = CircuitAnalysisResult.analyze(rc);

    for (final (size, scale, brightness) in [
      (const Size(360, 740), 1.3, Brightness.light),
      (const Size(360, 740), 1.3, Brightness.dark),
      (const Size(1280, 800), 1.0, Brightness.light),
      (const Size(1280, 800), 1.0, Brightness.dark),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      // ResultsPanel
      await tester.pumpWidget(
        _wrap(
          ResultsPanel(analysis: res, schematic: rc),
          brightness: brightness,
          textScale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // MultimeterCard
      await tester.pumpWidget(
        _wrap(
          SingleChildScrollView(
            child: MultimeterCard(
              mode: MultimeterMode.voltage,
              isAcMode: true,
              onModeChanged: (_) {},
              activeProbeSlot: ActiveProbeSlot.red,
              onActiveProbeSlotChanged: (_) {},
              redPin: PinRef(part: 'C1', pin: 'a'),
              blackPin: null,
              effectiveBlackPin: PinRef(part: 'GND', pin: 'g'),
              voltageReading: null,
              acVoltageReading: const Complex(5, -5),
              tappedPart: null,
              tappedPartCurrent: null,
              tappedPartPower: null,
              tappedWireCurrent: null,
              tappedSeriesElement: null,
              isWireTap: false,
              theveninResult: null,
              theveninError: null,
              elementOptions: const ['V1', 'R1', 'C1'],
              excludedIds: const {},
              onToggleExclude: (_) {},
              statusMessage: null,
              canSavePrimary: true,
              onClearProbes: () {},
              onSavePrimary: () {},
              onSaveNorton: () {},
              onClose: () {},
            ),
          ),
          brightness: brightness,
          textScale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // SchematicCanvas with AC overlay
      await tester.pumpWidget(
        _wrap(
          SchematicCanvas(
            schematic: rc,
            conversion: res.conversion,
            nodeOfPoint: res.conversion?.nodeOfPoint,
            acSolution: res.acSolution,
            showNodeBadges: true,
            showWireCurrents: true,
          ),
          brightness: brightness,
          textScale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    // WhatIfSheet open smoke check at 360x740 (1.3x)
    tester.view.physicalSize = const Size(360, 740);
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showWhatIfComparison(
              context,
              baselineSchematic: rc,
              baselineAnalysis: res,
            ),
            child: const Text('open'),
          ),
        ),
        textScale: 1.3,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}
