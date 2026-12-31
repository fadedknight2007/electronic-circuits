import 'package:circuit_core/circuit_core.dart' as core;
import 'package:material_ui/material_ui.dart';

import '../state/circuit_analysis.dart';
import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/typography.dart';
import 'auxiliary_explain_sheet.dart';
import 'error_banner.dart';

class ResultsPanel extends StatelessWidget {
  const ResultsPanel({
    super.key,
    required this.analysis,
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
    final hasQueries =
        analysis.queryAnswers.isNotEmpty || analysis.queryErrorTitle != null;
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final netlist = analysis.netlist;
    final solution = analysis.solution;
    final nodes = solution != null
        ? (solution.nodeVoltages.keys.toList()..sort(_compareNodeNames))
        : const <String>[];

    final showSecondaryMissingControl =
        analysis.missingValueIds.isNotEmpty &&
        analysis.missingControlIds.isNotEmpty;
    if (!analysis.isValid &&
        !hasQueries &&
        onManageQueries == null &&
        onOpenWhatIf == null &&
        whatIfDisabledReason == null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: ErrorBanner(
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
      );
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (!analysis.isValid) ...[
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
          const SizedBox(height: 14),
        ],
        if (!analysis.isValid &&
            (onOpenWhatIf != null || whatIfDisabledReason != null)) ...[
          _WhatIfEntryCard(
            onPressed: null,
            disabledReason:
                whatIfDisabledReason ??
                analysis.errorTitle ??
                'مدار پایه قابل حل نیست.',
          ),
          const SizedBox(height: 14),
        ],
        if (hasQueries || onManageQueries != null) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  hasQueries
                      ? 'پاسخ پرسش‌ها و معادل تونن/نورتون'
                      : 'پرسش‌های مدار',
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (onManageQueries != null)
                FilledButton.tonalIcon(
                  onPressed: onManageQueries,
                  icon: const Icon(Icons.manage_search_rounded, size: 17),
                  label: Text(
                    queryCount > 0
                        ? 'مدیریت پرسش‌ها ($queryCount)'
                        : 'مدیریت پرسش‌ها',
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.surfaceAlt,
                    foregroundColor: tokens.ink,
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(
                      fontFamily: kPersianFontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (analysis.queryErrorTitle != null)
            ErrorBanner(
              title: analysis.queryErrorTitle!,
              message: analysis.queryErrorMessage ?? '',
              involvedIds: analysis.queryErrorIds,
            )
          else if (analysis.queryAnswers.isNotEmpty)
            Column(
              children: [
                for (final ans in analysis.queryAnswers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _QueryAnswerCard(answer: ans),
                  ),
              ],
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                ),
              ),
              child: Text(
                'برای محاسبه ولتاژ دو نقطه، جریان/توان یک شاخه یا معادل تونن و نورتون از «مدیریت پرسش‌ها» استفاده کنید.',
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: 14),
        ],
        if (analysis.isValid && netlist != null && solution != null) ...[
          _PowerBalanceCard(analysis: analysis),
          const SizedBox(height: 14),
          Text(
            'ولتاژ گره‌ها',
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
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
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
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
                dataRowMaxHeight: double.infinity,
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
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          if (onOpenWhatIf != null || whatIfDisabledReason != null) ...[
            const SizedBox(height: 14),
            _WhatIfEntryCard(
              onPressed: onOpenWhatIf,
              disabledReason: onOpenWhatIf == null
                  ? whatIfDisabledReason
                  : null,
            ),
          ],
        ],
      ],
    );
  }

  DataRow _buildRow(
    BuildContext context,
    core.Element element,
    core.Solution solution,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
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
      statusColor = tokens.warning;
    } else {
      statusLabel = 'تولیدکننده';
      statusColor = tokens.success;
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
              style: engineeringTextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        DataCell(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              element.type.jsonName,
              style: engineeringTextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        DataCell(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    formatCurrent(current),
                    style: engineeringTextStyle(fontSize: 12.5),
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
        ),
        DataCell(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              formatPower(power),
              style: engineeringTextStyle(fontSize: 12.5),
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

class _QueryAnswerCard extends StatelessWidget {
  const _QueryAnswerCard({required this.answer});

  final core.QueryAnswer answer;

  String _formatNullable(double? val, String Function(double) fmt) =>
      val == null ? 'تعریف‌نشده' : fmt(val);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final cardBorder = colorScheme.primary.withValues(alpha: 0.28);
    final cardBg = colorScheme.primaryContainer.withValues(alpha: 0.22);

    switch (answer) {
      case core.VoltageAnswer(:final between, :final voltage):
        return _simpleRow(
          context,
          title: 'اختلاف ولتاژ',
          keyText: 'V(${between[0]}, ${between[1]})',
          valueText: formatVoltage(voltage),
          bg: cardBg,
          border: cardBorder,
        );
      case core.CurrentAnswer(:final element, :final current):
        return _simpleRow(
          context,
          title: 'جریان شاخه',
          keyText: 'I($element)',
          valueText: formatCurrent(current),
          note: isNegativeCurrent(current) ? kNegativeCurrentNote : null,
          bg: cardBg,
          border: cardBorder,
        );
      case core.PowerAnswer(:final element, :final power):
        return _simpleRow(
          context,
          title: 'توان شاخه',
          keyText: 'P($element)',
          valueText: formatPower(power),
          bg: cardBg,
          border: cardBorder,
        );
      case core.TheveninAnswer(:final port, :final exclude, :final result):
        return _equivalentCard(
          context,
          title: 'معادل تونن (Thevenin)',
          port: port,
          exclude: exclude,
          result: result,
          metrics: [
            ('Vth', _formatNullable(result.vth, formatVoltage)),
            ('Isc', _formatNullable(result.isc, formatCurrent)),
            ('Rth', _formatNullable(result.rth, formatResistance)),
          ],
          negativeCurrentNote:
              result.isc != null && isNegativeCurrent(result.isc!)
              ? 'جهت واقعی Isc خلاف پیکان مرجع'
              : null,
        );
      case core.NortonAnswer(
        :final port,
        :final exclude,
        :final isc,
        :final rth,
        :final result,
      ):
        return _equivalentCard(
          context,
          title: 'معادل نورتون (Norton)',
          port: port,
          exclude: exclude,
          result: result,
          metrics: [
            ('Isc', _formatNullable(isc, formatCurrent)),
            ('Rth', _formatNullable(rth, formatResistance)),
          ],
          negativeCurrentNote: isc != null && isNegativeCurrent(isc)
              ? 'جهت واقعی Isc خلاف پیکان مرجع'
              : null,
        );
    }
  }

  Widget _simpleRow(
    BuildContext context, {
    required String title,
    required String keyText,
    required String valueText,
    String? note,
    required Color bg,
    required Color border,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        keyText,
                        style: engineeringTextStyle(
                          fontSize: 11.5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  valueText,
                  style: engineeringTextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 5),
            Row(
              children: [
                Icon(Icons.swap_horiz_rounded, size: 14, color: tokens.warning),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    note,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: tokens.warning,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _equivalentCard(
    BuildContext context, {
    required String title,
    required List<String> port,
    required List<String> exclude,
    required core.TheveninResult result,
    required List<(String, String)> metrics,
    String? negativeCurrentNote,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.tertiaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.tertiary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bolt_rounded, size: 17, color: colorScheme.tertiary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  'port (${port[0]}, ${port[1]})',
                  style: engineeringTextStyle(
                    fontSize: 11.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          if (exclude.isNotEmpty) ...[
            const SizedBox(height: 5),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'بار حذف‌شده:',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                for (final id in exclude)
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.surface.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: colorScheme.outlineVariant),
                      ),
                      child: Text(
                        id,
                        style: engineeringTextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (label, val) in metrics)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      '$label = $val',
                      style: engineeringTextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (negativeCurrentNote != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(Icons.swap_horiz_rounded, size: 14, color: tokens.warning),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    negativeCurrentNote,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: tokens.warning,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _AuxExplainButton(
                label: 'مراحل مدار باز',
                available: result.vth != null,
                onPressed: () => showAuxiliaryExplainSheet(
                  context,
                  kind: AuxiliaryCircuitKind.openCircuit,
                  result: result,
                  port: port,
                ),
              ),
              _AuxExplainButton(
                label: 'مراحل اتصال کوتاه',
                available: result.isc != null,
                onPressed: () => showAuxiliaryExplainSheet(
                  context,
                  kind: AuxiliaryCircuitKind.shortCircuit,
                  result: result,
                  port: port,
                ),
              ),
              _AuxExplainButton(
                label: 'مراحل منبع تست',
                available: result.rth != null,
                onPressed: () => showAuxiliaryExplainSheet(
                  context,
                  kind: AuxiliaryCircuitKind.testSource,
                  result: result,
                  port: port,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AuxExplainButton extends StatelessWidget {
  const _AuxExplainButton({
    required this.label,
    required this.available,
    required this.onPressed,
  });

  final String label;
  final bool available;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(
        available ? Icons.school_outlined : Icons.error_outline_rounded,
        size: 14,
        color: available ? colorScheme.tertiary : colorScheme.error,
      ),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: available ? colorScheme.onSurface : colorScheme.error,
        ),
      ),
      style: OutlinedButton.styleFrom(
        backgroundColor: colorScheme.surface.withValues(alpha: 0.85),
        side: BorderSide(
          color: available
              ? colorScheme.outlineVariant
              : colorScheme.error.withValues(alpha: 0.45),
        ),
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        minimumSize: const Size(0, 32),
      ),
    );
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
                style: engineeringTextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatVoltage(voltage),
                style: engineeringTextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WhatIfEntryCard extends StatelessWidget {
  const _WhatIfEntryCard({required this.onPressed, this.disabledReason});

  final VoidCallback? onPressed;
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: enabled
            ? colorScheme.secondaryContainer.withValues(alpha: 0.4)
            : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: enabled
              ? colorScheme.secondary.withValues(alpha: 0.3)
              : colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.compare_arrows_rounded,
                size: 18,
                color: enabled
                    ? colorScheme.secondary
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'تحلیل حساسیت و چه می‌شود اگر؟',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: enabled
                        ? colorScheme.onSurface
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: onPressed,
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: const Text(
                  'مقایسه (قبل و بعد)',
                  style: TextStyle(fontSize: 11.5),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: colorScheme.secondaryContainer,
                  foregroundColor: colorScheme.onSecondaryContainer,
                  disabledBackgroundColor: colorScheme.surfaceContainerHighest,
                  disabledForegroundColor: colorScheme.onSurfaceVariant,
                  textStyle: const TextStyle(
                    fontFamily: kPersianFontFamily,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                ),
              ),
            ],
          ),
          if (!enabled && disabledReason != null) ...[
            const SizedBox(height: 5),
            Text(
              'غیرفعال: $disabledReason',
              style: TextStyle(fontSize: 11.5, color: colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }
}

class _PowerBalanceCard extends StatelessWidget {
  const _PowerBalanceCard({required this.analysis});

  final CircuitAnalysisResult analysis;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final balanced = analysis.isPowerBalanced;
    final netlist = analysis.netlist!;
    final sol = analysis.solution!;
    final color = balanced ? tokens.success : tokens.warning;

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
              style: engineeringTextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
