import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart' as core;
import 'package:material_ui/material_ui.dart';

import '../state/circuit_analysis.dart';
import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/multimeter.dart';
import '../utils/typography.dart';
import 'error_banner.dart';

/// First workspace tab: «نتایج».
///
/// Displays the dark power-balance hero card, node voltage pill chips, and
/// branch cards (`< 640` width) or full-width table (`>= 640` width) selected
/// strictly by `LayoutBuilder` constraints.
class ResultsPanel extends StatelessWidget {
  const ResultsPanel({
    super.key,
    required this.analysis,
    this.schematic,
    this.queryCount = 0,
    this.selectedPartId,
    this.highlightedNodes = const {},
    this.onPartTap,
    this.onNodeTap,
    this.onManageQueries,
    this.onOpenWhatIf,
    this.whatIfDisabledReason,
  });

  final CircuitAnalysisResult analysis;
  final core.Schematic? schematic;
  final int queryCount;
  final String? selectedPartId;
  final Set<String> highlightedNodes;
  final ValueChanged<String>? onPartTap;
  final ValueChanged<String>? onNodeTap;
  final VoidCallback? onManageQueries;
  final VoidCallback? onOpenWhatIf;
  final String? whatIfDisabledReason;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final netlist = analysis.netlist;
    if (analysis.mode == AnalysisMode.ac &&
        analysis.acSolution != null &&
        netlist != null) {
      return _AcResultsView(
        analysis: analysis,
        netlist: netlist,
        acSolution: analysis.acSolution!,
        schematic: schematic,
        selectedPartId: selectedPartId,
        highlightedNodes: highlightedNodes,
        onPartTap: onPartTap,
        onNodeTap: onNodeTap,
      );
    }
    final solution = analysis.solution;
    final nodes = solution != null
        ? (solution.nodeVoltages.keys.toList()..sort(_compareNodeNames))
        : const <String>[];

    final showSecondaryMissingControl =
        analysis.missingValueIds.isNotEmpty &&
        analysis.missingControlIds.isNotEmpty;

    if (!analysis.isValid || netlist == null || solution == null) {
      return ListView(
        key: const PageStorageKey<String>('results_panel_scroll'),
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          ErrorBanner(
            title: analysis.errorTitle ?? 'خطا در تحلیل مدار',
            message: analysis.errorMessage ?? '',
            involvedIds: analysis.involvedIds,
            secondaryLabel: showSecondaryMissingControl
                ? 'منابع وابسته بدون مرجع کنترل:'
                : null,
            secondaryIds: showSecondaryMissingControl
                ? analysis.missingControlIds
                : const [],
          ),
        ],
      );
    }

    double totalAbsorbed = 0.0;
    double totalSupplied = 0.0;
    for (final raw in solution.elementPowers.values) {
      final p = cleanZero(raw);
      if (p > 0) {
        totalAbsorbed += p;
      } else if (p < 0) {
        totalSupplied += -p;
      }
    }

    final partsById = <String, core.SchematicPart>{
      if (schematic != null)
        for (final part in schematic!.parts) part.id: part,
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final useCards = constraints.maxWidth < 640;

        return ListView(
          key: const PageStorageKey<String>('results_panel_scroll'),
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            _PowerBalanceHeroCard(
              analysis: analysis,
              totalAbsorbed: totalAbsorbed,
              totalSupplied: totalSupplied,
            ),
            if (analysis.positiveFeedbackIds.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              _PositiveFeedbackWarningCard(
                opampIds: analysis.positiveFeedbackIds.toList()..sort(),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text(
              'ولتاژ گره‌ها',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700, color: tokens.ink),
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final node in nodes)
                  _NodeVoltageChip(
                    node: node,
                    voltageText: formatVoltage(solution.nodeVoltages[node]!),
                    isGround: node == netlist.ground,
                    isHighlighted: highlightedNodes.contains(node),
                    onTap: () => onNodeTap?.call(node),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'جریان و توان شاخه‌ها',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700, color: tokens.ink),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (useCards)
              Column(
                children: [
                  for (final element in netlist.elements)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: _BranchCard(
                        element: element,
                        part: partsById[element.id],
                        conversion: analysis.conversion,
                        solution: solution,
                        totalAbsorbed: totalAbsorbed,
                        isSelected: element.id == selectedPartId,
                        onTap: onPartTap != null
                            ? () => onPartTap!(element.id)
                            : null,
                      ),
                    ),
                ],
              )
            else
              _BranchTable(
                elements: netlist.elements,
                partsById: partsById,
                conversion: analysis.conversion,
                solution: solution,
                selectedPartId: selectedPartId,
                onPartTap: onPartTap,
              ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'قرارداد علامت غیرفعال: توان مثبت یعنی مصرف‌کننده و توان منفی یعنی تولیدکننده توان.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: tokens.inkMuted),
            ),
          ],
        );
      },
    );
  }

  int _compareNodeNames(String a, String b) {
    final na = double.tryParse(a);
    final nb = double.tryParse(b);
    if (na != null && nb != null) return na.compareTo(nb);
    return a.compareTo(b);
  }
}

/// Renders a single engineering quantity using a preformatted string so a
/// future phase can display phasor strings (`A ∠ θ`) without changing API.
class _QuantityChip extends StatelessWidget {
  const _QuantityChip({required this.label, required this.valueText});

  final String label;
  final String valueText;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: tokens.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          '$label = $valueText',
          style: engineeringTextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: tokens.ink,
          ),
        ),
      ),
    );
  }
}

class _BranchCard extends StatelessWidget {
  const _BranchCard({
    required this.element,
    required this.part,
    required this.conversion,
    required this.solution,
    required this.totalAbsorbed,
    required this.isSelected,
    this.onTap,
  });

  final core.Element element;
  final core.SchematicPart? part;
  final core.ConversionResult? conversion;
  final core.Solution solution;
  final double totalAbsorbed;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final current = solution.elementCurrents[element.id] ?? 0.0;
    final power = cleanZero(solution.elementPowers[element.id] ?? 0.0);
    final voltage = part != null
        ? branchVoltageForPart(part!, conversion?.nodeOfPoint, solution)
        : null;

    final partType = part?.type ?? _partTypeFromElementType(element.type);
    final (boxBg, boxFg) = tokens.partIconBoxColors(partType);

    final (statusLabel, statusColor) = _powerStatus(tokens, power);
    final absorbedFraction = power > 0 && totalAbsorbed > 1e-15
        ? (power / totalAbsorbed).clamp(0.0, 1.0)
        : 0.0;

    return Material(
      color: isSelected
          ? tokens.primary.withValues(alpha: 0.08)
          : tokens.surface,
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(
              color: isSelected ? tokens.primary : tokens.outline,
              width: isSelected ? 1.5 : 1.0,
            ),
            boxShadow: isSelected ? null : tokens.cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Row 1: icon box, id, type (Expanded) + non-truncating status chip
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: boxBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      element.type.jsonName.substring(0, 1),
                      style: engineeringTextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: boxFg,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            element.id,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: engineeringTextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.ink,
                            ),
                          ),
                        ),
                        Text(
                          partTypeShortLabel(partType),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppRadius.capsule),
                    ),
                    child: Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              // Row 2: V, I, P in Wrap (LTR)
              Wrap(
                spacing: AppSpacing.xs + 2,
                runSpacing: AppSpacing.xs + 2,
                children: [
                  if (voltage != null)
                    _QuantityChip(
                      label: element.type == core.ElementType.opamp
                          ? 'V_out'
                          : 'V',
                      valueText: formatVoltage(voltage),
                    ),
                  _QuantityChip(
                    label: element.type == core.ElementType.opamp ? 'I_out' : 'I',
                    valueText: formatCurrent(current),
                  ),
                  _QuantityChip(label: 'P', valueText: formatPower(power)),
                ],
              ),
              if (isNegativeCurrent(current)) ...[
                const SizedBox(height: AppSpacing.xs + 2),
                Text(
                  kNegativeCurrentNote,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.warning,
                  ),
                ),
              ],
              if (absorbedFraction > 0) ...[
                const SizedBox(height: AppSpacing.sm),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.capsule),
                  child: LinearProgressIndicator(
                    value: absorbedFraction,
                    minHeight: 4,
                    backgroundColor: tokens.surfaceAlt,
                    valueColor: AlwaysStoppedAnimation<Color>(tokens.warning),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BranchTable extends StatelessWidget {
  const _BranchTable({
    required this.elements,
    required this.partsById,
    required this.conversion,
    required this.solution,
    required this.selectedPartId,
    this.onPartTap,
  });

  final List<core.Element> elements;
  final Map<String, core.SchematicPart> partsById;
  final core.ConversionResult? conversion;
  final core.Solution solution;
  final String? selectedPartId;
  final ValueChanged<String>? onPartTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: tokens.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(1.2),
          1: FlexColumnWidth(0.9),
          2: FlexColumnWidth(1.3),
          3: FlexColumnWidth(1.3),
          4: FlexColumnWidth(1.3),
          5: FlexColumnWidth(1.4),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(
          horizontalInside: BorderSide(color: tokens.outline, width: 1),
        ),
        children: [
          TableRow(
            decoration: BoxDecoration(color: tokens.surfaceAlt),
            children: [
              _headerCell(tokens, 'المان'),
              _headerCell(tokens, 'نوع'),
              _headerCell(tokens, 'ولتاژ'),
              _headerCell(tokens, 'جریان'),
              _headerCell(tokens, 'توان'),
              _headerCell(tokens, 'وضعیت'),
            ],
          ),
          for (final element in elements) _buildDataRow(tokens, element),
        ],
      ),
    );
  }

  Widget _headerCell(AppTokens tokens, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: tokens.inkMuted,
        ),
      ),
    );
  }

  TableRow _buildDataRow(AppTokens tokens, core.Element element) {
    final current = solution.elementCurrents[element.id] ?? 0.0;
    final power = cleanZero(solution.elementPowers[element.id] ?? 0.0);
    final part = partsById[element.id];
    final voltage = part != null
        ? branchVoltageForPart(part, conversion?.nodeOfPoint, solution)
        : null;
    final isSelected = element.id == selectedPartId;
    final (statusLabel, statusColor) = _powerStatus(tokens, power);

    Widget tapWrap(Widget child) => InkWell(
      onTap: onPartTap != null ? () => onPartTap!(element.id) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: child,
      ),
    );

    return TableRow(
      decoration: BoxDecoration(
        color: isSelected
            ? tokens.primary.withValues(alpha: 0.09)
            : Colors.transparent,
      ),
      children: [
        tapWrap(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              element.id,
              style: engineeringTextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: tokens.ink,
              ),
            ),
          ),
        ),
        tapWrap(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              element.type.jsonName,
              style: engineeringTextStyle(fontSize: 12, color: tokens.inkMuted),
            ),
          ),
        ),
        tapWrap(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              voltage != null
                  ? (element.type == core.ElementType.opamp
                        ? 'V_out ${formatVoltage(voltage)}'
                        : formatVoltage(voltage))
                  : '—',
              style: engineeringTextStyle(fontSize: 12, color: tokens.ink),
            ),
          ),
        ),
        tapWrap(
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  formatCurrent(current),
                  style: engineeringTextStyle(fontSize: 12, color: tokens.ink),
                ),
              ),
              if (isNegativeCurrent(current))
                Text(
                  kNegativeCurrentNote,
                  style: TextStyle(
                    fontSize: 10,
                    color: tokens.warning,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
        tapWrap(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              formatPower(power),
              style: engineeringTextStyle(fontSize: 12, color: tokens.ink),
            ),
          ),
        ),
        tapWrap(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppRadius.capsule),
            ),
            child: Text(
              statusLabel,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: statusColor,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

(String, Color) _powerStatus(AppTokens tokens, double power) {
  if (power.abs() < 1e-12) {
    return ('خنثی', tokens.inkMuted);
  }
  if (power > 0) {
    return ('مصرف‌کننده', tokens.warning);
  }
  return ('تولیدکننده', tokens.success);
}

core.PartType _partTypeFromElementType(core.ElementType type) {
  return switch (type) {
    core.ElementType.r => core.PartType.r,
    core.ElementType.v => core.PartType.v,
    core.ElementType.i => core.PartType.i,
    core.ElementType.vcvs => core.PartType.vcvs,
    core.ElementType.vccs => core.PartType.vccs,
    core.ElementType.ccvs => core.PartType.ccvs,
    core.ElementType.cccs => core.PartType.cccs,
    core.ElementType.opamp => core.PartType.opamp,
    core.ElementType.c => core.PartType.c,
    core.ElementType.l => core.PartType.l,
  };
}

class _PositiveFeedbackWarningCard extends StatelessWidget {
  const _PositiveFeedbackWarningCard({required this.opampIds});

  final List<String> opampIds;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      key: const Key('positive_feedback_warning_card'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.warningContainer,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: tokens.warning.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, size: 20, color: tokens.warning),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'هشدار: فیدبک مثبت برای ${opampIds.join('، ')} تشخیص داده شد؛ این جواب ریاضی در مدار واقعی پایدار نیست.',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: tokens.warning,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NodeVoltageChip extends StatelessWidget {
  const _NodeVoltageChip({
    required this.node,
    required this.voltageText,
    required this.isGround,
    required this.isHighlighted,
    this.onTap,
  });

  final String node;
  final String voltageText;
  final bool isGround;
  final bool isHighlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final bg = isHighlighted
        ? tokens.primary.withValues(alpha: 0.14)
        : tokens.surface;
    final border = isHighlighted ? tokens.primary : tokens.outline;

    return Material(
      color: bg,
      shape: StadiumBorder(
        side: BorderSide(color: border, width: isHighlighted ? 1.5 : 1),
      ),
      child: InkWell(
        onTap: isGround ? null : onTap,
        customBorder: const StadiumBorder(),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isGround ? 'GND ($node)' : 'N$node',
                  style: engineeringTextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: tokens.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  voltageText,
                  style: engineeringTextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PowerBalanceHeroCard extends StatelessWidget {
  const _PowerBalanceHeroCard({
    required this.analysis,
    required this.totalAbsorbed,
    required this.totalSupplied,
  });

  final CircuitAnalysisResult analysis;
  final double totalAbsorbed;
  final double totalSupplied;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final balanced = analysis.isPowerBalanced;
    final netlist = analysis.netlist!;
    final sol = analysis.solution!;
    final statusColor = balanced ? tokens.success : tokens.warning;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: tokens.emphasis,
        borderRadius: BorderRadius.circular(AppRadius.card),
        boxShadow: tokens.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    balanced
                        ? Icons.verified_rounded
                        : Icons.warning_amber_rounded,
                    color: statusColor,
                    size: 20,
                  ),
                  const SizedBox(width: AppSpacing.xs + 2),
                  Flexible(
                    child: Text(
                      balanced ? 'تعادل توان برقرار است' : 'بررسی تعادل توان',
                      style: TextStyle(
                        color: tokens.onEmphasis,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                '${sol.nodeVoltages.length} گره • ${netlist.elements.length} المان',
                style: TextStyle(
                  fontSize: 12,
                  color: tokens.onEmphasis.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              'ΣP = ${formatPower(analysis.totalPower)}',
              style: engineeringTextStyle(
                color: tokens.onEmphasis,
                fontWeight: FontWeight.w700,
                fontSize: 22,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: [
              _HeroTotal(
                label: 'مصرف‌شده',
                valueText: formatPower(totalAbsorbed),
                color: tokens.onEmphasis.withValues(alpha: 0.85),
              ),
              _HeroTotal(
                label: 'تولیدشده',
                valueText: formatPower(totalSupplied),
                color: tokens.onEmphasis.withValues(alpha: 0.85),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroTotal extends StatelessWidget {
  const _HeroTotal({
    required this.label,
    required this.valueText,
    required this.color,
  });

  final String label;
  final String valueText;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label: ', style: TextStyle(fontSize: 12, color: color)),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            valueText,
            style: engineeringTextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _AcResultsView extends StatelessWidget {
  const _AcResultsView({
    required this.analysis,
    required this.netlist,
    required this.acSolution,
    this.schematic,
    this.selectedPartId,
    this.highlightedNodes = const {},
    this.onPartTap,
    this.onNodeTap,
  });

  final CircuitAnalysisResult analysis;
  final core.Netlist netlist;
  final core.AcSolution acSolution;
  final core.Schematic? schematic;
  final String? selectedPartId;
  final Set<String> highlightedNodes;
  final ValueChanged<String>? onPartTap;
  final ValueChanged<String>? onNodeTap;

  int _compareNodeNames(String a, String b) {
    final na = double.tryParse(a);
    final nb = double.tryParse(b);
    if (na != null && nb != null) return na.compareTo(nb);
    return a.compareTo(b);
  }

  core.Complex? _branchAcVoltage(
    core.SchematicPart? part,
    core.ConversionResult? conversion,
  ) {
    final nodeOfPoint = conversion?.nodeOfPoint;
    if (part == null || part.type == core.PartType.gnd || nodeOfPoint == null) {
      return null;
    }
    if (part.type == core.PartType.opamp) {
      final nOut = nodeOfPoint[part.pins[2]];
      return nOut != null ? acSolution.nodeVoltages[nOut] : null;
    }
    if (part.pins.length < 2) return null;
    final nA = nodeOfPoint[part.pins[0]];
    final nB = nodeOfPoint[part.pins[1]];
    if (nA == null || nB == null) return null;
    final va = acSolution.nodeVoltages[nA];
    final vb = acSolution.nodeVoltages[nB];
    if (va == null || vb == null) return null;
    return va - vb;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final nodes = acSolution.nodeVoltages.keys.toList()
      ..sort(_compareNodeNames);
    final totalS = analysis.totalComplexPower;
    final balanced = analysis.isAcPowerBalanced;
    final statusColor = balanced ? tokens.success : tokens.warning;
    final freq = netlist.acFrequency;

    final partsById = <String, core.SchematicPart>{
      if (schematic != null)
        for (final part in schematic!.parts) part.id: part,
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final useCards = constraints.maxWidth < 640;

        return ListView(
          key: const PageStorageKey<String>('results_panel_scroll'),
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Container(
              key: const Key('ac_power_balance_hero'),
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: tokens.emphasis,
                borderRadius: BorderRadius.circular(AppRadius.card),
                boxShadow: tokens.cardShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            balanced
                                ? Icons.verified_rounded
                                : Icons.warning_amber_rounded,
                            color: statusColor,
                            size: 20,
                          ),
                          const SizedBox(width: AppSpacing.xs + 2),
                          Flexible(
                            child: Text(
                              balanced
                                  ? 'تعادل توان مختلط برقرار است'
                                  : 'بررسی تعادل توان مختلط',
                              style: TextStyle(
                                color: tokens.onEmphasis,
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (freq != null)
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            'f = ${formatEngineering(freq.omega / (2.0 * math.pi), 'Hz', significantDigits: 3)} • ω = ${formatEngineering(freq.omega, 'rad/s', significantDigits: 3)}',
                            style: engineeringTextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.onEmphasis.withValues(alpha: 0.85),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.xs,
                    children: [
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          'ΣP = ${formatEngineering(totalS.re, 'W')}',
                          style: engineeringTextStyle(
                            color: tokens.onEmphasis,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          'ΣQ = ${formatEngineering(totalS.im, 'var')}',
                          style: engineeringTextStyle(
                            color: tokens.onEmphasis,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'مرجع فازور: دامنه پیک کسینوسی (S = ½·V·I*)',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: tokens.onEmphasis.withValues(alpha: 0.78),
                    ),
                  ),
                ],
              ),
            ),
            if (analysis.positiveFeedbackIds.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              _PositiveFeedbackWarningCard(
                opampIds: analysis.positiveFeedbackIds.toList()..sort(),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text(
              'ولتاژ فازوری گره‌ها',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700, color: tokens.ink),
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final node in nodes)
                  _AcNodeVoltageChip(
                    node: node,
                    voltage: acSolution.nodeVoltages[node]!,
                    isGround: node == netlist.ground,
                    isHighlighted: highlightedNodes.contains(node),
                    onTap: () => onNodeTap?.call(node),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'فازور جریان و توان مختلط شاخه‌ها',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700, color: tokens.ink),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (useCards)
              Column(
                children: [
                  for (final element in netlist.elements)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: _AcBranchCard(
                        element: element,
                        part: partsById[element.id],
                        voltage: _branchAcVoltage(
                          partsById[element.id],
                          analysis.conversion,
                        ),
                        current:
                            acSolution.elementCurrents[element.id] ??
                            core.Complex.zero,
                        power:
                            acSolution.elementPowers[element.id] ??
                            core.Complex.zero,
                        isSelected: element.id == selectedPartId,
                        onTap: onPartTap != null
                            ? () => onPartTap!(element.id)
                            : null,
                      ),
                    ),
                ],
              )
            else
              _AcBranchTable(
                elements: netlist.elements,
                partsById: partsById,
                conversion: analysis.conversion,
                acSolution: acSolution,
                selectedPartId: selectedPartId,
                onPartTap: onPartTap,
                voltageFor: (el) =>
                    _branchAcVoltage(partsById[el.id], analysis.conversion),
              ),
          ],
        );
      },
    );
  }
}

class _AcNodeVoltageChip extends StatelessWidget {
  const _AcNodeVoltageChip({
    required this.node,
    required this.voltage,
    required this.isGround,
    required this.isHighlighted,
    this.onTap,
  });

  final String node;
  final core.Complex voltage;
  final bool isGround;
  final bool isHighlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final bg = isHighlighted
        ? tokens.primary.withValues(alpha: 0.14)
        : tokens.surface;
    final border = isHighlighted ? tokens.primary : tokens.outline;

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        side: BorderSide(color: border, width: isHighlighted ? 1.5 : 1),
      ),
      child: InkWell(
        onTap: isGround ? null : onTap,
        borderRadius: BorderRadius.circular(AppRadius.field),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isGround ? 'GND ($node)' : 'N$node',
                      style: engineeringTextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: tokens.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      formatAcPhasorPolar(voltage, 'V'),
                      style: engineeringTextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: tokens.ink,
                      ),
                    ),
                  ],
                ),
                if (!isGround) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${formatComplexRect(voltage, significantDigits: 3)} V • RMS ${formatAcRms(voltage, 'V')}',
                    style: engineeringTextStyle(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AcBranchCard extends StatelessWidget {
  const _AcBranchCard({
    required this.element,
    required this.part,
    required this.voltage,
    required this.current,
    required this.power,
    required this.isSelected,
    this.onTap,
  });

  final core.Element element;
  final core.SchematicPart? part;
  final core.Complex? voltage;
  final core.Complex current;
  final core.Complex power;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final partType = part?.type ?? _partTypeFromElementType(element.type);
    final (boxBg, boxFg) = tokens.partIconBoxColors(partType);
    final cls = classifyAcPower(power);
    final badgeColor = cls.isNeutral
        ? tokens.inkMuted
        : (cls.isSource ? tokens.success : tokens.warning);

    return Material(
      color: isSelected
          ? tokens.primary.withValues(alpha: 0.08)
          : tokens.surface,
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(
              color: isSelected ? tokens.primary : tokens.outline,
              width: isSelected ? 1.5 : 1.0,
            ),
            boxShadow: isSelected ? null : tokens.cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: boxBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      element.type.jsonName.substring(0, 1),
                      style: engineeringTextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: boxFg,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            element.id,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: engineeringTextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.ink,
                            ),
                          ),
                        ),
                        Text(
                          partTypeShortLabel(partType),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppRadius.capsule),
                    ),
                    child: Text(
                      cls.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: badgeColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs + 2,
                runSpacing: AppSpacing.xs + 2,
                children: [
                  if (voltage != null)
                    _QuantityChip(
                      label: element.type == core.ElementType.opamp
                          ? 'V_out'
                          : 'V',
                      valueText: formatAcPhasorPolar(voltage!, 'V'),
                    ),
                  _QuantityChip(
                    label: element.type == core.ElementType.opamp ? 'I_out' : 'I',
                    valueText: formatAcPhasorPolar(current, 'A'),
                  ),
                  _QuantityChip(
                    label: 'S',
                    valueText: formatAcPowerBreakdown(power),
                  ),
                  _QuantityChip(
                    label: '|S|',
                    valueText: formatEngineering(
                      power.abs,
                      'VA',
                      significantDigits: 3,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AcBranchTable extends StatelessWidget {
  const _AcBranchTable({
    required this.elements,
    required this.partsById,
    required this.conversion,
    required this.acSolution,
    required this.selectedPartId,
    required this.voltageFor,
    this.onPartTap,
  });

  final List<core.Element> elements;
  final Map<String, core.SchematicPart> partsById;
  final core.ConversionResult? conversion;
  final core.AcSolution acSolution;
  final String? selectedPartId;
  final core.Complex? Function(core.Element) voltageFor;
  final ValueChanged<String>? onPartTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: tokens.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(0.9),
          1: FlexColumnWidth(1.3),
          2: FlexColumnWidth(1.3),
          3: FlexColumnWidth(1.6),
          4: FlexColumnWidth(1.4),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(
          horizontalInside: BorderSide(color: tokens.outline, width: 1),
        ),
        children: [
          TableRow(
            decoration: BoxDecoration(color: tokens.surfaceAlt),
            children: [
              for (final h in const ['المان', 'ولتاژ', 'جریان', 'توان مختلط', 'وضعیت / PF'])
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  child: Text(
                    h,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
            ],
          ),
          for (final element in elements) _buildRow(tokens, element),
        ],
      ),
    );
  }

  TableRow _buildRow(AppTokens tokens, core.Element element) {
    final v = voltageFor(element);
    final i = acSolution.elementCurrents[element.id] ?? core.Complex.zero;
    final s = acSolution.elementPowers[element.id] ?? core.Complex.zero;
    final cls = classifyAcPower(s);
    final badgeColor = cls.isNeutral
        ? tokens.inkMuted
        : (cls.isSource ? tokens.success : tokens.warning);
    final isSelected = element.id == selectedPartId;

    Widget tapWrap(Widget child) => InkWell(
      onTap: onPartTap != null ? () => onPartTap!(element.id) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: child,
      ),
    );

    return TableRow(
      decoration: BoxDecoration(
        color: isSelected
            ? tokens.primary.withValues(alpha: 0.09)
            : Colors.transparent,
      ),
      children: [
        tapWrap(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              element.id,
              style: engineeringTextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: tokens.ink,
              ),
            ),
          ),
        ),
        tapWrap(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              v != null
                  ? (element.type == core.ElementType.opamp
                        ? 'V_out ${formatAcPhasorPolar(v, 'V')}'
                        : formatAcPhasorPolar(v, 'V'))
                  : '—',
              style: engineeringTextStyle(fontSize: 11.5, color: tokens.ink),
            ),
          ),
        ),
        tapWrap(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              formatAcPhasorPolar(i, 'A'),
              style: engineeringTextStyle(fontSize: 11.5, color: tokens.ink),
            ),
          ),
        ),
        tapWrap(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              '${formatAcPowerBreakdown(s)} (${formatEngineering(s.abs, 'VA', significantDigits: 3)})',
              style: engineeringTextStyle(fontSize: 11, color: tokens.ink),
            ),
          ),
        ),
        tapWrap(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppRadius.capsule),
            ),
            child: Text(
              cls.label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: badgeColor,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
