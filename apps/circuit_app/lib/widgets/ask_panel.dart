import 'package:circuit_core/circuit_core.dart' as core;
import 'package:material_ui/material_ui.dart';

import '../state/circuit_analysis.dart';
import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/typography.dart';
import 'auxiliary_explain_sheet.dart';
import 'error_banner.dart';

/// Third workspace tab: «پرسش و What-If».
///
/// Hosts saved query answers (voltage, current, power, Thevenin/Norton with
/// auxiliary circuit buttons), the query manager trigger, the on-canvas
/// multimeter trigger, and the What-If comparison entry card.
class AskPanel extends StatelessWidget {
  const AskPanel({
    super.key,
    required this.analysis,
    this.queryCount = 0,
    this.onManageQueries,
    this.onOpenWhatIf,
    this.whatIfDisabledReason,
    this.onOpenMultimeter,
    this.multimeterDisabledReason,
  });

  final CircuitAnalysisResult analysis;
  final int queryCount;
  final VoidCallback? onManageQueries;
  final VoidCallback? onOpenWhatIf;
  final String? whatIfDisabledReason;
  final VoidCallback? onOpenMultimeter;
  final String? multimeterDisabledReason;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final hasQueries =
        analysis.queryAnswers.isNotEmpty ||
        analysis.acQueryAnswers.isNotEmpty ||
        analysis.queryErrorTitle != null;

    return ListView(
      key: const PageStorageKey<String>('ask_panel_scroll'),
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (onManageQueries != null)
              FilledButton.tonalIcon(
                onPressed: onManageQueries,
                icon: const Icon(Icons.manage_search_rounded, size: 18),
                label: Text(
                  queryCount > 0
                      ? 'مدیریت پرسش‌ها ($queryCount)'
                      : 'مدیریت پرسش‌ها',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.surfaceAlt,
                  foregroundColor: tokens.ink,
                  disabledBackgroundColor: tokens.surfaceAlt,
                  disabledForegroundColor: tokens.inkMuted,
                  minimumSize: const Size(48, 48),
                  textStyle: const TextStyle(
                    fontFamily: kPersianFontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                ),
              ),
            if (onOpenMultimeter != null || multimeterDisabledReason != null)
              FilledButton.tonalIcon(
                onPressed: onOpenMultimeter,
                icon: const Icon(Icons.electrical_services_rounded, size: 18),
                label: const Text('مولتی‌متر'),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.surfaceAlt,
                  foregroundColor: tokens.ink,
                  disabledBackgroundColor: tokens.surfaceAlt,
                  disabledForegroundColor: tokens.inkMuted,
                  minimumSize: const Size(48, 48),
                  textStyle: const TextStyle(
                    fontFamily: kPersianFontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                ),
              ),
          ],
        ),
        if (onOpenMultimeter == null && multimeterDisabledReason != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'مولتی‌متر غیرفعال: $multimeterDisabledReason',
            style: TextStyle(fontSize: 11.5, color: tokens.error),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        if (onOpenWhatIf != null || whatIfDisabledReason != null) ...[
          _WhatIfEntryCard(
            onPressed: onOpenWhatIf,
            disabledReason: onOpenWhatIf == null ? whatIfDisabledReason : null,
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        Text(
          hasQueries ? 'پاسخ پرسش‌ها و معادل تونن/نورتون' : 'پرسش‌های مدار',
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w700, color: tokens.ink),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (analysis.queryErrorTitle != null) ...[
          ErrorBanner(
            title: analysis.queryErrorTitle!,
            message: analysis.queryErrorMessage ?? '',
            involvedIds: analysis.queryErrorIds,
          ),
          if (onManageQueries != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonalIcon(
                onPressed: onManageQueries,
                icon: const Icon(Icons.manage_search_rounded, size: 18),
                label: const Text('مدیریت پرسش‌ها'),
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
              ),
            ),
          ],
        ] else if (analysis.acQueryAnswers.isNotEmpty)
          Column(
            children: [
              for (final ans in analysis.acQueryAnswers)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _AcQueryAnswerCard(answer: ans),
                ),
            ],
          )
        else if (analysis.queryAnswers.isNotEmpty)
          Column(
            children: [
              for (final ans in analysis.queryAnswers)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _QueryAnswerCard(answer: ans),
                ),
            ],
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.md,
            ),
            decoration: BoxDecoration(
              color: tokens.surfaceAlt,
              borderRadius: BorderRadius.circular(AppRadius.field),
              border: Border.all(color: tokens.outline),
            ),
            child: Text(
              'برای محاسبه ولتاژ دو نقطه، جریان/توان یک شاخه یا معادل تونن و نورتون از «مدیریت پرسش‌ها» یا «مولتی‌متر» استفاده کنید.',
              style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
            ),
          ),
      ],
    );
  }
}

class _QueryAnswerCard extends StatelessWidget {
  const _QueryAnswerCard({required this.answer});

  final core.QueryAnswer answer;

  String _formatNullable(double? val, String Function(double) fmt) =>
      val == null ? 'تعریف‌نشده' : fmt(val);

  @override
  Widget build(BuildContext context) {
    switch (answer) {
      case core.VoltageAnswer(:final between, :final voltage):
        return _simpleRow(
          context,
          title: 'اختلاف ولتاژ',
          keyText: 'V(${between[0]}, ${between[1]})',
          valueText: formatVoltage(voltage),
        );
      case core.CurrentAnswer(:final element, :final current):
        return _simpleRow(
          context,
          title: 'جریان شاخه',
          keyText: 'I($element)',
          valueText: formatCurrent(current),
          note: isNegativeCurrent(current) ? kNegativeCurrentNote : null,
        );
      case core.PowerAnswer(:final element, :final power):
        return _simpleRow(
          context,
          title: 'توان شاخه',
          keyText: 'P($element)',
          valueText: formatPower(power),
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
  }) {
    final tokens = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: tokens.outline),
        boxShadow: tokens.cardShadow,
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
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.ink,
                      ),
                    ),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        keyText,
                        style: engineeringTextStyle(
                          fontSize: 11.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  valueText,
                  style: engineeringTextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: tokens.primary,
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
    final tokens = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: tokens.outline),
        boxShadow: tokens.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.bolt_rounded, size: 18, color: tokens.accent),
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                  color: tokens.ink,
                ),
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceAlt,
                    borderRadius: BorderRadius.circular(AppRadius.capsule),
                  ),
                  child: Text(
                    'port (${port[0]}, ${port[1]})',
                    style: engineeringTextStyle(
                      fontSize: 11.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (exclude.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs + 2),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'بار حذف‌شده:',
                  style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                ),
                for (final id in exclude)
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.surfaceAlt,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: tokens.outline),
                      ),
                      child: Text(
                        id,
                        style: engineeringTextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs + 2,
            children: [
              for (final (label, val) in metrics)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm + 2,
                    vertical: AppSpacing.xs + 2,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceAlt,
                    borderRadius: BorderRadius.circular(AppRadius.iconBox),
                    border: Border.all(color: tokens.outline),
                  ),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      '$label = $val',
                      style: engineeringTextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                        color: tokens.ink,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (negativeCurrentNote != null) ...[
            const SizedBox(height: AppSpacing.xs + 2),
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
          const SizedBox(height: AppSpacing.sm + 2),
          Wrap(
            spacing: AppSpacing.xs + 2,
            runSpacing: AppSpacing.xs + 2,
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
    final tokens = AppTokens.of(context);
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(
        available ? Icons.school_outlined : Icons.error_outline_rounded,
        size: 16,
        color: available ? tokens.primary : tokens.error,
      ),
      label: Text(
        label,
        style: TextStyle(
          fontFamily: kPersianFontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: available ? tokens.ink : tokens.error,
        ),
      ),
      style: OutlinedButton.styleFrom(
        backgroundColor: tokens.surface,
        side: BorderSide(
          color: available
              ? tokens.outline
              : tokens.error.withValues(alpha: 0.45),
        ),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm + 2),
        minimumSize: const Size(48, 48),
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
    final tokens = AppTokens.of(context);
    final enabled = onPressed != null;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: enabled ? tokens.surface : tokens.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: tokens.outline),
        boxShadow: enabled ? tokens.cardShadow : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.compare_arrows_rounded,
                    size: 19,
                    color: enabled ? tokens.primary : tokens.inkMuted,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      'تحلیل حساسیت و چه می‌شود اگر؟',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: enabled ? tokens.ink : tokens.inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
              FilledButton.tonalIcon(
                onPressed: onPressed,
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: const Text('مقایسه (قبل و بعد)'),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.surfaceAlt,
                  foregroundColor: tokens.ink,
                  disabledBackgroundColor: tokens.surfaceAlt,
                  disabledForegroundColor: tokens.inkMuted,
                  minimumSize: const Size(48, 48),
                  textStyle: const TextStyle(
                    fontFamily: kPersianFontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                ),
              ),
            ],
          ),
          if (!enabled && disabledReason != null) ...[
            const SizedBox(height: AppSpacing.xs + 2),
            Text(
              'غیرفعال: $disabledReason',
              style: TextStyle(fontSize: 11.5, color: tokens.error),
            ),
          ],
        ],
      ),
    );
  }
}

class _AcQueryAnswerCard extends StatelessWidget {
  const _AcQueryAnswerCard({required this.answer});

  final core.AcQueryAnswer answer;

  @override
  Widget build(BuildContext context) {
    switch (answer) {
      case core.AcVoltageAnswer(:final between, :final voltage):
        return _simpleAcRow(
          context,
          title: 'اختلاف ولتاژ AC',
          keyText: 'V(${between[0]}, ${between[1]})',
          valueText: formatAcPhasorPolar(voltage, 'V'),
          subText:
              '${formatComplexRect(voltage, significantDigits: 3)} V • RMS ${formatAcRms(voltage, 'V')}',
        );
      case core.AcCurrentAnswer(:final element, :final current):
        return _simpleAcRow(
          context,
          title: 'جریان شاخه AC',
          keyText: 'I($element)',
          valueText: formatAcPhasorPolar(current, 'A'),
          subText:
              '${formatComplexRect(current, significantDigits: 3)} A • RMS ${formatAcRms(current, 'A')}',
        );
      case core.AcPowerAnswer(:final element, :final power):
        final cls = classifyAcPower(power);
        return _simpleAcRow(
          context,
          title: 'توان مختلط شاخه',
          keyText: 'S($element)',
          valueText: formatAcPowerBreakdown(power),
          subText:
              '|S| = ${formatEngineering(power.abs, 'VA', significantDigits: 3)} • ${cls.label}',
        );
      case core.AcTheveninAnswer(:final port, :final exclude, :final result):
        return _acEquivalentCard(
          context,
          title: 'معادل تونن AC (Thevenin)',
          port: port,
          exclude: exclude,
          result: result,
          metrics: [
            (
              'Vth',
              result.vth == null
                  ? 'تعریف‌نشده'
                  : formatAcPhasorPolar(result.vth!, 'V'),
            ),
            (
              'Isc',
              result.isc == null
                  ? 'تعریف‌نشده'
                  : formatAcPhasorPolar(result.isc!, 'A'),
            ),
            ('Zth', formatAcImpedance(result.zth)),
          ],
        );
      case core.AcNortonAnswer(
        :final port,
        :final exclude,
        :final isc,
        :final zth,
        :final result,
      ):
        return _acEquivalentCard(
          context,
          title: 'معادل نورتون AC (Norton)',
          port: port,
          exclude: exclude,
          result: result,
          metrics: [
            (
              'Isc',
              isc == null ? 'تعریف‌نشده' : formatAcPhasorPolar(isc, 'A'),
            ),
            ('Zth', formatAcImpedance(zth)),
          ],
        );
    }
  }

  Widget _simpleAcRow(
    BuildContext context, {
    required String title,
    required String keyText,
    required String valueText,
    required String subText,
  }) {
    final tokens = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: tokens.outline),
        boxShadow: tokens.cardShadow,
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
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.ink,
                      ),
                    ),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        keyText,
                        style: engineeringTextStyle(
                          fontSize: 11.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  valueText,
                  style: engineeringTextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: tokens.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              subText,
              style: engineeringTextStyle(
                fontSize: 11,
                color: tokens.inkMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _acEquivalentCard(
    BuildContext context, {
    required String title,
    required List<String> port,
    required List<String> exclude,
    required core.TheveninAcResult result,
    required List<(String, String)> metrics,
  }) {
    final tokens = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: tokens.outline),
        boxShadow: tokens.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.bolt_rounded, size: 18, color: tokens.accent),
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                  color: tokens.ink,
                ),
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceAlt,
                    borderRadius: BorderRadius.circular(AppRadius.capsule),
                  ),
                  child: Text(
                    'port (${port[0]}, ${port[1]})',
                    style: engineeringTextStyle(
                      fontSize: 11.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (exclude.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs + 2),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'بار حذف‌شده:',
                  style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                ),
                for (final id in exclude)
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.surfaceAlt,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: tokens.outline),
                      ),
                      child: Text(
                        id,
                        style: engineeringTextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs + 2,
            children: [
              for (final (label, val) in metrics)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm + 2,
                    vertical: AppSpacing.xs + 2,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceAlt,
                    borderRadius: BorderRadius.circular(AppRadius.iconBox),
                    border: Border.all(color: tokens.outline),
                  ),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      '$label = $val',
                      style: engineeringTextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                        color: tokens.ink,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (result.zLoad != null && result.pMax != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: tokens.surfaceAlt,
                borderRadius: BorderRadius.circular(AppRadius.field),
                border: Border.all(color: tokens.outline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'انتقال حداکثر توان (Maximum Power Transfer)',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      'Z_L = Z_th* = ${formatAcImpedance(result.zLoad)}  •  P_max = ${formatPower(result.pMax!)}',
                      style: engineeringTextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: tokens.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm + 2),
          Wrap(
            spacing: AppSpacing.xs + 2,
            runSpacing: AppSpacing.xs + 2,
            children: [
              _AuxExplainButton(
                label: 'مراحل مدار باز',
                available: result.vth != null,
                onPressed: () => showAuxiliaryExplainSheet(
                  context,
                  kind: AuxiliaryCircuitKind.openCircuit,
                  acResult: result,
                  port: port,
                ),
              ),
              _AuxExplainButton(
                label: 'مراحل اتصال کوتاه',
                available: result.isc != null,
                onPressed: () => showAuxiliaryExplainSheet(
                  context,
                  kind: AuxiliaryCircuitKind.shortCircuit,
                  acResult: result,
                  port: port,
                ),
              ),
              _AuxExplainButton(
                label: 'مراحل منبع تست',
                available: result.zth != null,
                onPressed: () => showAuxiliaryExplainSheet(
                  context,
                  kind: AuxiliaryCircuitKind.testSource,
                  acResult: result,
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
