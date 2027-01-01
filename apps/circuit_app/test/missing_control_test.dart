import 'dart:ui' as ui;

import 'package:circuit_app/data/sample_circuits.dart';
import 'package:circuit_app/main.dart';
import 'package:circuit_app/state/circuit_analysis.dart';
import 'package:circuit_app/state/schematic_editor.dart';
import 'package:circuit_app/utils/equation_formatter.dart';
import 'package:circuit_app/utils/grid_geometry.dart';
import 'package:circuit_app/widgets/error_banner.dart';
import 'package:circuit_app/widgets/part_inspector_dialog.dart';
import 'package:circuit_app/widgets/schematic_canvas.dart';
import 'package:circuit_app/widgets/schematic_painter.dart';
import 'package:circuit_core/circuit_core.dart' as core;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/workspace_actions.dart';

class _RecordingPaintCanvas implements ui.Canvas {
  _RecordingPaintCanvas(this._inner);

  final ui.Canvas _inner;
  final List<int> strokeColors = [];
  final List<int> fillColors = [];

  @override
  void drawRRect(ui.RRect rrect, ui.Paint paint) {
    fillColors.add(paint.color.toARGB32());
    _inner.drawRRect(rrect, paint);
  }

  @override
  void drawPath(ui.Path path, ui.Paint paint) {
    if (paint.style == ui.PaintingStyle.stroke) {
      strokeColors.add(paint.color.toARGB32());
    } else {
      fillColors.add(paint.color.toARGB32());
    }
    _inner.drawPath(path, paint);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return Function.apply(
      switch (invocation.memberName) {
        #drawRect => _inner.drawRect,
        #drawLine => _inner.drawLine,
        #drawCircle => _inner.drawCircle,
        #drawParagraph => _inner.drawParagraph,
        #save => _inner.save,
        #restore => _inner.restore,
        #translate => _inner.translate,
        #rotate => _inner.rotate,
        #scale => _inner.scale,
        #clipRect => _inner.clipRect,
        #clipRRect => _inner.clipRRect,
        #clipPath => _inner.clipPath,
        #transform => _inner.transform,
        _ => throw UnimplementedError('${invocation.memberName}'),
      },
      invocation.positionalArguments,
      invocation.namedArguments,
    );
  }
}

void main() {
  group('MissingControl formatting and analysis', () {
    test('describeCircuitError maps MissingControl to Persian message', () {
      final info = describeCircuitError(
        core.MissingControl(const ['E1', 'F1']),
      );
      expect(info.title.trim(), isNotEmpty);
      expect(info.message.trim(), isNotEmpty);
      expect(info.involvedIds, equals(['E1', 'F1']));
    });

    test('CircuitAnalysisResult exposes MissingControl when values exist', () {
      final schematic = core.Schematic(
        version: 2,
        parts: [
          core.SchematicPart(
            id: 'V1',
            type: core.PartType.v,
            pins: const [core.GridPoint(0, 0), core.GridPoint(0, 4)],
            value: 10,
          ),
          core.SchematicPart(
            id: 'E1',
            type: core.PartType.vcvs,
            pins: const [core.GridPoint(4, 0), core.GridPoint(4, 4)],
            value: 2,
          ),
          core.SchematicPart(
            id: 'G1',
            type: core.PartType.gnd,
            pins: const [core.GridPoint(0, 4)],
          ),
        ],
        wires: const [],
      );

      final result = CircuitAnalysisResult.analyze(schematic);
      expect(result.isValid, isFalse);
      expect(result.errorTitle, 'مرجع کنترل منبع وابسته وارد نشده است');
      expect(result.involvedIds, equals(['E1']));
      expect(result.missingValueIds, isEmpty);
      expect(result.missingControlIds, equals(['E1']));
    });

    test(
      'CircuitAnalysisResult exposes both missing lists when both are absent',
      () {
        final schematic = core.Schematic(
          version: 2,
          parts: [
            core.SchematicPart(
              id: 'R1',
              type: core.PartType.r,
              pins: const [core.GridPoint(0, 0), core.GridPoint(4, 0)],
              value: null,
            ),
            core.SchematicPart(
              id: 'E1',
              type: core.PartType.vcvs,
              pins: const [core.GridPoint(4, 0), core.GridPoint(4, 4)],
              value: 2,
            ),
            core.SchematicPart(
              id: 'H1',
              type: core.PartType.ccvs,
              pins: const [core.GridPoint(8, 0), core.GridPoint(8, 4)],
              value: null,
            ),
            core.SchematicPart(
              id: 'G1',
              type: core.PartType.gnd,
              pins: const [core.GridPoint(0, 4)],
            ),
          ],
          wires: const [],
        );

        final result = CircuitAnalysisResult.analyze(schematic);
        expect(result.isValid, isFalse);
        expect(result.errorTitle, 'مقدار المان‌ها وارد نشده است');
        expect(result.involvedIds, equals(['R1', 'H1']));
        expect(result.missingValueIds, equals(['R1', 'H1']));
        expect(result.missingControlIds, equals(['E1', 'H1']));
      },
    );

    test(
      'partTypeForControlKind preserves output kind across all combinations',
      () {
        expect(
          partTypeForControlKind(core.PartType.vcvs, core.ControlKind.voltage),
          core.PartType.vcvs,
        );
        expect(
          partTypeForControlKind(core.PartType.vcvs, core.ControlKind.current),
          core.PartType.ccvs,
        );
        expect(
          partTypeForControlKind(core.PartType.ccvs, core.ControlKind.voltage),
          core.PartType.vcvs,
        );
        expect(
          partTypeForControlKind(core.PartType.ccvs, core.ControlKind.current),
          core.PartType.ccvs,
        );
        expect(
          partTypeForControlKind(core.PartType.vccs, core.ControlKind.voltage),
          core.PartType.vccs,
        );
        expect(
          partTypeForControlKind(core.PartType.vccs, core.ControlKind.current),
          core.PartType.cccs,
        );
        expect(
          partTypeForControlKind(core.PartType.cccs, core.ControlKind.voltage),
          core.PartType.vccs,
        );
        expect(
          partTypeForControlKind(core.PartType.cccs, core.ControlKind.current),
          core.PartType.cccs,
        );
      },
    );
  });

  group('Cascade delete with null controls', () {
    test('removePartCascade removes referenced dependents and keeps unrelated null-control parts', () {
      final schematic = core.Schematic(
        version: 2,
        parts: [
          core.SchematicPart(
            id: 'R1',
            type: core.PartType.r,
            pins: const [core.GridPoint(0, 0), core.GridPoint(4, 0)],
            value: 1000,
          ),
          core.SchematicPart(
            id: 'E1',
            type: core.PartType.vcvs,
            pins: const [core.GridPoint(4, 0), core.GridPoint(4, 4)],
            value: 2,
            control: core.SchematicControl.voltage([
              core.PinRef(part: 'R1', pin: 'a'),
              core.PinRef(part: 'R1', pin: 'b'),
            ]),
          ),
          core.SchematicPart(
            id: 'G_UNSET',
            type: core.PartType.vccs,
            pins: const [core.GridPoint(8, 0), core.GridPoint(8, 4)],
            value: 0.5,
          ),
          core.SchematicPart(
            id: 'F_CHAIN',
            type: core.PartType.cccs,
            pins: const [core.GridPoint(12, 0), core.GridPoint(12, 4)],
            value: 3,
            control: core.SchematicControl.current('E1'),
          ),
          core.SchematicPart(
            id: 'GND1',
            type: core.PartType.gnd,
            pins: const [core.GridPoint(0, 4)],
          ),
        ],
        wires: const [],
        queries: [
          core.SchematicCurrentQuery('R1'),
          core.SchematicPowerQuery('G_UNSET'),
        ],
      );

      final impact = SchematicEditor.analyzeDeletion(schematic, 'R1');
      expect(impact.dependentPartIds, unorderedEquals(['E1', 'F_CHAIN']));
      expect(
        impact.affectedQueries,
        equals([core.SchematicCurrentQuery('R1')]),
      );

      final cleaned = SchematicEditor.removePartCascade(schematic, 'R1');
      expect(
        cleaned.parts.map((p) => p.id).toList(),
        equals(['G_UNSET', 'GND1']),
      );
      expect(cleaned.queries, equals([core.SchematicPowerQuery('G_UNSET')]));

      // Removing the null-control dependent source directly succeeds cleanly.
      final afterRemoveUnset = SchematicEditor.removePartCascade(
        cleaned,
        'G_UNSET',
      );
      expect(
        afterRemoveUnset.parts.map((p) => p.id).toList(),
        equals(['GND1']),
      );
      expect(afterRemoveUnset.queries, isEmpty);
    });
  });

  group('Visual highlight and control picker widgets', () {
    test(
      'SchematicPainter highlights dependent source with control == null',
      () {
        const amberStroke = 0xFFD97706;
        const amberFill = 0xFFFEF3C7;

        List<int> recordColors(core.SchematicPart dep) {
          final s = core.Schematic(
            version: 2,
            parts: [
              core.SchematicPart(
                id: 'V1',
                type: core.PartType.v,
                pins: const [core.GridPoint(0, 0), core.GridPoint(0, 4)],
                value: 10,
              ),
              dep,
            ],
            wires: const [],
          );
          final geometry = GridGeometry.forSchematic(
            s,
            minCols: 10,
            minRows: 6,
          );
          final painter = SchematicPainter(
            schematic: s,
            geometry: geometry,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF0F4C81),
            ),
            showGrid: false,
            showNodeBadges: false,
          );
          final recorder = ui.PictureRecorder();
          final canvas = _RecordingPaintCanvas(ui.Canvas(recorder));
          painter.paint(canvas, geometry.canvasSize);
          recorder.endRecording().dispose();
          return [...canvas.strokeColors, ...canvas.fillColors];
        }

        final missingCtrl = recordColors(
          core.SchematicPart(
            id: 'E1',
            type: core.PartType.vcvs,
            pins: const [core.GridPoint(4, 0), core.GridPoint(4, 4)],
            value: 2,
          ),
        );
        final withCtrl = recordColors(
          core.SchematicPart(
            id: 'E1',
            type: core.PartType.vcvs,
            pins: const [core.GridPoint(4, 0), core.GridPoint(4, 4)],
            value: 2,
            control: core.SchematicControl.voltage([
              core.PinRef(part: 'V1', pin: 'a'),
              core.PinRef(part: 'V1', pin: 'b'),
            ]),
          ),
        );

        expect(missingCtrl, contains(amberStroke));
        expect(missingCtrl, contains(amberFill));
        expect(withCtrl, isNot(contains(amberStroke)));
        expect(withCtrl, isNot(contains(amberFill)));
      },
    );

    testWidgets(
      'control picker switches VCVS to CCVS and VCCS to CCCS in one undo step',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const CircuitApp());
        await tester.pumpAndSettle();

        // Load the VCVS dependent source preset from drawer.
        final preset = sampleCircuits.firstWhere(
          (p) => p.id == 'dependent_vcvs',
        );
        await selectSampleFromDrawer(tester, preset.title);

        SchematicCanvas currentCanvas() =>
            tester.widget<SchematicCanvas>(find.byType(SchematicCanvas));

        final originalE1 = currentCanvas().schematic.parts.firstWhere(
          (p) => p.type == core.PartType.vcvs,
        );
        expect(originalE1.control, isNotNull);
        expect(originalE1.control!.isVoltage, isTrue);

        // Select E1 from the ResultsPanel cards.
        final e1Label = find.text(originalE1.id).last;
        await tester.ensureVisible(e1Label);
        await tester.pumpAndSettle();
        await tester.tap(e1Label);
        await tester.pumpAndSettle();

        // Open part inspector for E1.
        await tester.tap(find.text('ویرایش'));
        await tester.pumpAndSettle();

        // Switch control kind to current -> type automatically switches to CCVS.
        final currBtn = find.text('کنترل جریان (I)');
        await tester.ensureVisible(currBtn);
        await tester.pumpAndSettle();
        await tester.tap(currBtn);
        await tester.pumpAndSettle();
        expect(find.text('نوع المان به CCVS تغییر می‌کند.'), findsOneWidget);

        // Select a reference element (R1) for current control.
        final currDropdown = find.byType(DropdownButtonFormField<String>);
        await tester.ensureVisible(currDropdown);
        await tester.pumpAndSettle();
        await tester.tap(currDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('R1').last);
        await tester.pumpAndSettle();

        // Apply changes.
        await tester.tap(find.text('اعمال تغییرات'));
        await tester.pumpAndSettle();

        final afterEditE1 = currentCanvas().schematic.parts.firstWhere(
          (p) => p.id == originalE1.id,
        );
        expect(afterEditE1.type, core.PartType.ccvs);
        expect(
          afterEditE1.control,
          equals(core.SchematicControl.current('R1')),
        );

        // A single Undo restores BOTH type (VCVS) and original voltage control.
        await tester.tap(find.byTooltip('واگرد (Undo)'));
        await tester.pumpAndSettle();

        final afterUndoE1 = currentCanvas().schematic.parts.firstWhere(
          (p) => p.id == originalE1.id,
        );
        expect(afterUndoE1.type, core.PartType.vcvs);
        expect(afterUndoE1.control, equals(originalE1.control));
      },
    );

    testWidgets(
      'control picker switches VCCS with null control to CCCS in one undo step',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const CircuitApp());
        await tester.pumpAndSettle();

        // Load a schematic with missing value (R1) and missing control (G1).
        const json = '''
        {
          "version": 2,
          "parts": [
            {"id": "V1", "type": "V", "pins": [[0, 0], [0, 4]], "value": 10},
            {"id": "R1", "type": "R", "pins": [[0, 0], [4, 0]], "value": null},
            {"id": "G1", "type": "VCCS", "pins": [[4, 0], [4, 4]], "value": 0.5, "control": null},
            {"id": "GND1", "type": "GND", "pins": [[0, 4]]}
          ],
          "wires": []
        }
        ''';

        await openJsonFromDrawer(tester);
        await tester.enterText(find.byType(TextField), json);
        await tester.tap(find.text('بارگذاری JSON'));
        await tester.pumpAndSettle();

        // Both missing value and missing control IDs are displayed together.
        final banner = tester.widget<ErrorBanner>(
          find.byType(ErrorBanner).first,
        );
        expect(banner.involvedIds, equals(['R1']));
        expect(banner.secondaryIds, equals(['G1']));

        // Open inspector directly on G1.
        SchematicCanvas currentCanvas() =>
            tester.widget<SchematicCanvas>(find.byType(SchematicCanvas));

        final loadedSchematic = currentCanvas().schematic;
        final g1 = loadedSchematic.parts.firstWhere((p) => p.id == 'G1');
        expect(g1.type, core.PartType.vccs);
        expect(g1.control, isNull);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    final action = await showPartInspectorDialog(
                      context,
                      schematic: loadedSchematic,
                      part: g1,
                    );
                    if (action is UpdatePartAction) {
                      expect(action.part.type, core.PartType.cccs);
                      expect(
                        action.part.control,
                        equals(core.SchematicControl.current('R1')),
                      );
                    } else {
                      fail('Expected UpdatePartAction');
                    }
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        final currBtn = find.text('کنترل جریان (I)');
        await tester.ensureVisible(currBtn);
        await tester.pumpAndSettle();
        await tester.tap(currBtn);
        await tester.pumpAndSettle();
        expect(find.text('نوع المان به CCCS تغییر می‌کند.'), findsOneWidget);

        final currDropdown = find.byType(DropdownButtonFormField<String>);
        await tester.ensureVisible(currDropdown);
        await tester.pumpAndSettle();
        await tester.tap(currDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('R1').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('اعمال تغییرات'));
        await tester.pumpAndSettle();
      },
    );
  });
}
