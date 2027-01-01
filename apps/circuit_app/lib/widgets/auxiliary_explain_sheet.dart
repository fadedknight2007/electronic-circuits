import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/typography.dart';
import 'error_banner.dart';
import 'explanation_panel.dart';

enum AuxiliaryCircuitKind { openCircuit, shortCircuit, testSource }

/// Opens a modal bottom sheet displaying the step-by-step `explain()` /
/// `explainAc()` output for one of the Thevenin/Norton auxiliary circuits
/// (`openCircuit`, `shortCircuit`, or `testSource`). Gracefully displays an
/// [ErrorBanner] when the auxiliary sub-circuit cannot be solved.
Future<void> showAuxiliaryExplainSheet(
  BuildContext context, {
  required AuxiliaryCircuitKind kind,
  TheveninResult? result,
  TheveninAcResult? acResult,
  required List<String> port,
}) {
  assert(result != null || acResult != null);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
    ),
    constraints: const BoxConstraints(maxWidth: 620),
    builder: (context) => _AuxiliaryExplainSheet(
      kind: kind,
      result: result,
      acResult: acResult,
      port: port,
    ),
  );
}

class _AuxiliaryExplainSheet extends StatelessWidget {
  const _AuxiliaryExplainSheet({
    required this.kind,
    this.result,
    this.acResult,
    required this.port,
  });

  final AuxiliaryCircuitKind kind;
  final TheveninResult? result;
  final TheveninAcResult? acResult;
  final List<String> port;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isAc = acResult != null;

    final Netlist netlist;
    final String title;
    final String subtitle;
    final String metricLabel;
    final String metricValue;

    if (isAc) {
      final ac = acResult!;
      switch (kind) {
        case AuxiliaryCircuitKind.openCircuit:
          netlist = ac.openCircuit;
          title = 'مراحل مدار باز AC (محاسبه Vth)';
          subtitle =
              'پورت خروجی باز گذاشته می‌شود و اختلاف فازور دو سر آن به‌عنوان Vth محاسبه می‌گردد.';
          metricLabel = 'Vth';
          metricValue = ac.vth == null
              ? 'تعریف‌نشده'
              : formatAcPhasorPolar(ac.vth!, 'V');
        case AuxiliaryCircuitKind.shortCircuit:
          netlist = ac.shortCircuit;
          title = 'مراحل اتصال کوتاه AC (محاسبه Isc)';
          subtitle =
              'یک منبع ولتاژ صفر ولتی (__isc) به پورت متصل می‌شود و فازور جریان آن به‌عنوان Isc محاسبه می‌گردد.';
          metricLabel = 'Isc';
          metricValue = ac.isc == null
              ? 'تعریف‌نشده'
              : formatAcPhasorPolar(ac.isc!, 'A');
        case AuxiliaryCircuitKind.testSource:
          netlist = ac.testSource;
          title = 'مراحل منبع تست AC (محاسبه Zth)';
          subtitle =
              'همه منابع مستقل صفر می‌شوند و یک منبع جریان ۱∠0° آمپری (__test) به پورت اعمال می‌شود؛ فازور ولتاژ پورت برابر Zth است.';
          metricLabel = 'Zth';
          metricValue = formatAcImpedance(ac.zth);
      }
    } else {
      final dc = result!;
      switch (kind) {
        case AuxiliaryCircuitKind.openCircuit:
          netlist = dc.openCircuit;
          title = 'مراحل مدار باز (محاسبه Vth)';
          subtitle =
              'پورت خروجی باز گذاشته می‌شود و اختلاف ولتاژ دو سر آن به‌عنوان Vth محاسبه می‌گردد.';
          metricLabel = 'Vth';
          metricValue = dc.vth == null ? 'تعریف‌نشده' : formatVoltage(dc.vth!);
        case AuxiliaryCircuitKind.shortCircuit:
          netlist = dc.shortCircuit;
          title = 'مراحل اتصال کوتاه (محاسبه Isc)';
          subtitle =
              'یک منبع ولتاژ صفر ولتی (__isc) به پورت متصل می‌شود و جریان آن به‌عنوان Isc محاسبه می‌گردد.';
          metricLabel = 'Isc';
          metricValue = dc.isc == null ? 'تعریف‌نشده' : formatCurrent(dc.isc!);
        case AuxiliaryCircuitKind.testSource:
          netlist = dc.testSource;
          title = 'مراحل منبع تست (محاسبه Rth)';
          subtitle =
              'همه منابع مستقل صفر می‌شوند و یک منبع جریان ۱ آمپری (__test) به پورت اعمال می‌شود؛ ولتاژ پورت برابر Rth است.';
          metricLabel = 'Rth';
          metricValue =
              dc.rth == null ? 'تعریف‌نشده' : formatResistance(dc.rth!);
      }
    }

    Explanation? explanation;
    AcExplanation? acExplanation;
    ({String title, String message, List<String> involvedIds})? errorInfo;
    try {
      if (isAc) {
        acExplanation = explainAc(netlist);
      } else {
        explanation = explain(netlist);
      }
    } catch (error) {
      errorInfo = describeCircuitError(error);
    }

    final hasExplanation = explanation != null || acExplanation != null;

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
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 8, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: tokens.primary,
                      borderRadius: BorderRadius.circular(AppRadius.iconBox),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.school_outlined,
                      size: 20,
                      color: tokens.onPrimary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm + 2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.inkMuted,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs + 2,
                          children: [
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.surfaceAlt,
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.capsule,
                                  ),
                                  border: Border.all(color: tokens.outline),
                                ),
                                child: Text(
                                  'port (${port[0]}, ${port[1]})',
                                  style: engineeringTextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.ink,
                                  ),
                                ),
                              ),
                            ),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: hasExplanation
                                      ? tokens.primary.withValues(alpha: 0.12)
                                      : tokens.error.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.capsule,
                                  ),
                                ),
                                child: Text(
                                  '$metricLabel = $metricValue',
                                  style: engineeringTextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: hasExplanation
                                        ? tokens.primary
                                        : tokens.error,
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
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: tokens.outline),
            if (acExplanation != null)
              Flexible(
                child: AcExplanationStepsList(
                  explanation: acExplanation,
                  groundNode: netlist.ground,
                ),
              )
            else if (explanation != null)
              Flexible(
                child: ExplanationStepsList(
                  steps: explanation.steps,
                  groundNode: netlist.ground,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ErrorBanner(
                      title: 'این مدار کمکی قابل حل نیست',
                      message: '${errorInfo!.title}: ${errorInfo.message}',
                      involvedIds: errorInfo.involvedIds,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.surfaceAlt,
                          foregroundColor: tokens.ink,
                          minimumSize: const Size(48, 48),
                          textStyle: const TextStyle(
                            fontFamily: kPersianFontFamily,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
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
