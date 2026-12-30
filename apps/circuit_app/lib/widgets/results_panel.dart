import 'package:circuit_core/circuit_core.dart' as core;
import 'package:material_ui/material_ui.dart';

import '../state/circuit_analysis.dart';
import '../utils/equation_formatter.dart';
import 'error_banner.dart';

class ResultsPanel extends StatelessWidget {
  const ResultsPanel({
    super.key,
    required this.analysis,
    this.selectedPartId,
    this.highlightedNodes = const {},
    this.onPartTap,
    this.onNodeTap,
  });

  final CircuitAnalysisResult analysis;
  final String? selectedPartId;
  final Set<String> highlightedNodes;
  final ValueChanged<String>? onPartTap;
  final ValueChanged<String>? onNodeTap;

  @override
  Widget build(BuildContext context) {
    if (!analysis.isValid) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: ErrorBanner(
          title: analysis.errorTitle ?? 'خطا در تحلیل مدار',
          message: analysis.errorMessage ?? '',
          involvedIds: analysis.involvedIds,
        ),
      );
    }

    final netlist = analysis.netlist!;
    final solution = analysis.solution!;
    final colorScheme = Theme.of(context).colorScheme;
    final nodes = solution.nodeVoltages.keys.toList()..sort(_compareNodeNames);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _PowerBalanceCard(analysis: analysis),
        const SizedBox(height: 14),
        Text(
          'ولتاژ گره‌ها',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final node in nodes)
              _NodeVoltageChip(
                node: node,
                voltage: solution.nodeVoltages[node]!,
                isGround: node == netlist.ground,
                isHighlighted: highlightedNodes.contains(node),
                onTap: () => onNodeTap?.call(node),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          'جریان و توان شاخه‌ها',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 8),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: colorScheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 40,
              dataRowMinHeight: 40,
              dataRowMaxHeight: 46,
              columnSpacing: 18,
              horizontalMargin: 12,
              headingRowColor: WidgetStatePropertyAll(
                colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
              ),
              columns: const [
                DataColumn(label: Text('المان')),
                DataColumn(label: Text('نوع')),
                DataColumn(label: Text('جریان')),
                DataColumn(label: Text('توان')),
                DataColumn(label: Text('وضعیت')),
              ],
              rows: [
                for (final element in netlist.elements)
                  _buildRow(context, element, solution),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'قرارداد علامت غیرفعال: توان مثبت یعنی مصرف‌کننده و توان منفی یعنی تولیدکننده توان.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }

  DataRow _buildRow(
    BuildContext context,
    core.Element element,
    core.Solution solution,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final current = solution.elementCurrents[element.id] ?? 0.0;
    final power = cleanZero(solution.elementPowers[element.id] ?? 0.0);
    final isSelected = element.id == selectedPartId;

    final String statusLabel;
    final Color statusColor;
    if (power.abs() < 1e-12) {
      statusLabel = 'خنثی';
      statusColor = colorScheme.onSurfaceVariant;
    } else if (power > 0) {
      statusLabel = 'مصرف‌کننده';
      statusColor = const Color(0xFFB45309);
    } else {
      statusLabel = 'تولیدکننده';
      statusColor = const Color(0xFF047857);
    }

    return DataRow(
      selected: isSelected,
      onSelectChanged: onPartTap != null ? (_) => onPartTap!(element.id) : null,
      cells: [
        DataCell(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              element.id,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ),
        DataCell(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              element.type.jsonName,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        DataCell(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              formatCurrent(current),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
            ),
          ),
        ),
        DataCell(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              formatPower(power),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
            ),
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              statusLabel,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: statusColor,
              ),
            ),
          ),
        ),
      ],
    );
  }

  int _compareNodeNames(String a, String b) {
    final na = double.tryParse(a);
    final nb = double.tryParse(b);
    if (na != null && nb != null) return na.compareTo(nb);
    return a.compareTo(b);
  }
}

class _NodeVoltageChip extends StatelessWidget {
  const _NodeVoltageChip({
    required this.node,
    required this.voltage,
    required this.isGround,
    required this.isHighlighted,
    this.onTap,
  });

  final String node;
  final double voltage;
  final bool isGround;
  final bool isHighlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bg = isHighlighted
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerLow;
    final border = isHighlighted
        ? colorScheme.primary
        : colorScheme.outlineVariant;

    return InkWell(
      onTap: isGround ? null : onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isGround ? 'GND ($node)' : 'N$node',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatVoltage(voltage),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PowerBalanceCard extends StatelessWidget {
  const _PowerBalanceCard({required this.analysis});

  final CircuitAnalysisResult analysis;

  @override
  Widget build(BuildContext context) {
    final balanced = analysis.isPowerBalanced;
    final netlist = analysis.netlist!;
    final sol = analysis.solution!;
    final color = balanced ? const Color(0xFF047857) : const Color(0xFFB45309);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(
            balanced ? Icons.verified_rounded : Icons.warning_amber_rounded,
            color: color,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  balanced ? 'تعادل توان برقرار است' : 'بررسی تعادل توان',
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                Text(
                  '${sol.nodeVoltages.length} گره • ${netlist.elements.length} المان',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              'ΣP = ${formatPower(analysis.totalPower)}',
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
