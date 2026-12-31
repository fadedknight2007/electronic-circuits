import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/equation_formatter.dart';
import '../utils/typography.dart';
import 'error_banner.dart';
import 'explanation_panel.dart';

enum AuxiliaryCircuitKind { openCircuit, shortCircuit, testSource }

/// Opens a modal bottom sheet displaying the step-by-step `explain()` output
/// for one of the Thevenin/Norton auxiliary circuits (`openCircuit`,
/// `shortCircuit`, or `testSource`). Gracefully displays an [ErrorBanner] when
/// the auxiliary sub-circuit cannot be solved.
Future<void> showAuxiliaryExplainSheet(
  BuildContext context, {
  required AuxiliaryCircuitKind kind,
  required TheveninResult result,
  required List<String> port,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 620),
    builder: (context) =>
        _AuxiliaryExplainSheet(kind: kind, result: result, port: port),
  );
}

class _AuxiliaryExplainSheet extends StatelessWidget {
  const _AuxiliaryExplainSheet({
    required this.kind,
    required this.result,
    required this.port,
  });

  final AuxiliaryCircuitKind kind;
  final TheveninResult result;
  final List<String> port;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final Netlist netlist;
    final String title;
    final String subtitle;
    final String metricLabel;
    final String metricValue;

    switch (kind) {
      case AuxiliaryCircuitKind.openCircuit:
        netlist = result.openCircuit;
        title = 'مراحل مدار باز (محاسبه Vth)';
        subtitle = 'پورت خروجی باز گذاشته می‌شود و اختلاف ولتاژ دو سر آن به‌عنوان Vth محاسبه می‌گردد.';
        metricLabel = 'Vth';
        metricValue = result.vth == null
            ? 'تعریف‌نشده'
            : formatVoltage(result.vth!);
      case AuxiliaryCircuitKind.shortCircuit:
        netlist = result.shortCircuit;
        title = 'مراحل اتصال کوتاه (محاسبه Isc)';
        subtitle = 'یک منبع ولتاژ صفر ولتی (__isc) به پورت متصل می‌شود و جریان آن به‌عنوان Isc محاسبه می‌گردد.';
        metricLabel = 'Isc';
        metricValue = result.isc == null
            ? 'تعریف‌نشده'
            : formatCurrent(result.isc!);
      case AuxiliaryCircuitKind.testSource:
        netlist = result.testSource;
        title = 'مراحل منبع تست (محاسبه Rth)';
        subtitle = 'همه منابع مستقل صفر می‌شوند و یک منبع جریان ۱ آمپری (__test) به پورت اعمال می‌شود؛ ولتاژ پورت برابر Rth است.';
        metricLabel = 'Rth';
        metricValue = result.rth == null
            ? 'تعریف‌نشده'
            : formatResistance(result.rth!);
    }

    Explanation? explanation;
    ({String title, String message, List<String> involvedIds})? errorInfo;
    try {
      explanation = explain(netlist);
    } catch (error) {
      errorInfo = describeCircuitError(error);
    }

    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 8, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.school_outlined,
                      size: 22,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'port (${port[0]}, ${port[1]})',
                                  style: engineeringTextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: colorScheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: explanation != null
                                      ? colorScheme.primaryContainer
                                      : colorScheme.errorContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '$metricLabel = $metricValue',
                                  style: engineeringTextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: explanation != null
                                        ? colorScheme.onPrimaryContainer
                                        : colorScheme.onErrorContainer,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'بستن',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (explanation != null)
              Flexible(
                child: ExplanationStepsList(
                  steps: explanation.steps,
                  groundNode: netlist.ground,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ErrorBanner(
                      title: 'این مدار کمکی قابل حل نیست',
                      message: '${errorInfo!.title}: ${errorInfo.message}',
                      involvedIds: errorInfo.involvedIds,
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          backgroundColor: colorScheme.secondaryContainer,
                          foregroundColor: colorScheme.onSecondaryContainer,
                          textStyle: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('بستن'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
