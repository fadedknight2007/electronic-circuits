import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/multimeter.dart';
import '../utils/typography.dart';
import '../utils/wire_currents.dart';

/// Compact floating card displayed at the bottom of the canvas while the
/// on-canvas multimeter is active.
class MultimeterCard extends StatelessWidget {
  const MultimeterCard({
    super.key,
    required this.mode,
    required this.onModeChanged,
    required this.activeProbeSlot,
    required this.onActiveProbeSlotChanged,
    required this.redPin,
    required this.blackPin,
    required this.effectiveBlackPin,
    required this.voltageReading,
    required this.tappedPart,
    required this.tappedPartCurrent,
    required this.tappedPartPower,
    required this.tappedWireCurrent,
    required this.tappedSeriesElement,
    required this.isWireTap,
    required this.theveninResult,
    required this.theveninError,
    required this.elementOptions,
    required this.excludedIds,
    required this.onToggleExclude,
    required this.statusMessage,
    required this.canSavePrimary,
    required this.onClearProbes,
    required this.onSavePrimary,
    required this.onSaveNorton,
    required this.onClose,
    this.isAcMode = false,
    this.acVoltageReading,
    this.acPartCurrent,
    this.acPartPower,
    this.acWireCurrent,
    this.acTheveninResult,
  });

  final MultimeterMode mode;
  final bool isAcMode;
  final Complex? acVoltageReading;
  final Complex? acPartCurrent;
  final Complex? acPartPower;
  final ComplexWireSegmentCurrent? acWireCurrent;
  final TheveninAcResult? acTheveninResult;
  final ValueChanged<MultimeterMode> onModeChanged;
  final ActiveProbeSlot activeProbeSlot;
  final ValueChanged<ActiveProbeSlot> onActiveProbeSlotChanged;
  final PinRef? redPin;
  final PinRef? blackPin;
  final PinRef? effectiveBlackPin;
  final double? voltageReading;
  final SchematicPart? tappedPart;
  final double? tappedPartCurrent;
  final double? tappedPartPower;
  final WireSegmentCurrent? tappedWireCurrent;
  final SeriesWireElement? tappedSeriesElement;
  final bool isWireTap;
  final TheveninResult? theveninResult;
  final String? theveninError;
  final List<String> elementOptions;
  final Set<String> excludedIds;
  final ValueChanged<String> onToggleExclude;
  final String? statusMessage;
  final bool canSavePrimary;
  final VoidCallback onClearProbes;
  final VoidCallback onSavePrimary;
  final VoidCallback onSaveNorton;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: tokens.surface,
        elevation: 0,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Container(
          key: const Key('multimeter_card'),
          constraints: const BoxConstraints(maxWidth: 520),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: tokens.outline, width: 1),
            boxShadow: tokens.capsuleShadow,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Mode segments: V | I | P | Th
              SegmentedButton<MultimeterMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: MultimeterMode.voltage,
                    label: Text('V', textDirection: TextDirection.ltr),
                  ),
                  ButtonSegment(
                    value: MultimeterMode.current,
                    label: Text('I', textDirection: TextDirection.ltr),
                  ),
                  ButtonSegment(
                    value: MultimeterMode.power,
                    label: Text('P', textDirection: TextDirection.ltr),
                  ),
                  ButtonSegment(
                    value: MultimeterMode.thevenin,
                    label: Text('Th', textDirection: TextDirection.ltr),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: (sel) => onModeChanged(sel.first),
              ),
              const SizedBox(height: AppSpacing.sm),
              // Reading area
              _buildReadingArea(tokens),
              if (statusMessage != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  statusMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.warning,
                  ),
                ),
              ],
              if (mode == MultimeterMode.thevenin &&
                  elementOptions.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'حذف از مدار (exclude):',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkMuted,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final id in elementOptions)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FilterChip(
                              label: Text(
                                id,
                                style: engineeringTextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              selected: excludedIds.contains(id),
                              onSelected: (_) => onToggleExclude(id),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              // Action row
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      if (mode == MultimeterMode.thevenin) ...[
                        FilledButton.tonalIcon(
                          key: const Key('multimeter_save_thevenin'),
                          onPressed: canSavePrimary ? onSavePrimary : null,
                          icon: const Icon(
                            Icons.bookmark_add_outlined,
                            size: 17,
                          ),
                          label: const Text('ذخیره تونن'),
                          style: _neutralTonalStyle(tokens),
                        ),
                        FilledButton.tonalIcon(
                          key: const Key('multimeter_save_norton'),
                          onPressed: canSavePrimary ? onSaveNorton : null,
                          icon: const Icon(
                            Icons.bookmark_add_outlined,
                            size: 17,
                          ),
                          label: const Text('ذخیره نورتون'),
                          style: _neutralTonalStyle(tokens),
                        ),
                      ] else
                        FilledButton.tonalIcon(
                          key: const Key('multimeter_save_query'),
                          onPressed: canSavePrimary ? onSavePrimary : null,
                          icon: const Icon(
                            Icons.bookmark_add_outlined,
                            size: 17,
                          ),
                          label: const Text('ذخیره به‌عنوان پرسش'),
                          style: _neutralTonalStyle(tokens),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      TextButton(
                        key: const Key('multimeter_clear'),
                        onPressed: onClearProbes,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: tokens.inkMuted,
                        ),
                        child: const Text('پاک کردن پراب‌ها'),
                      ),
                      TextButton(
                        key: const Key('multimeter_close'),
                        onPressed: onClose,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: tokens.ink,
                        ),
                        child: const Text('بستن'),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  ButtonStyle _neutralTonalStyle(AppTokens tokens) => FilledButton.styleFrom(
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
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
  );

  Widget _buildReadingArea(AppTokens tokens) {
    switch (mode) {
      case MultimeterMode.voltage:
        if (isAcMode) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildProbeSlotChips(tokens, showGroundFallback: true),
              const SizedBox(height: AppSpacing.xs),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  acVoltageReading != null
                      ? formatAcPhasorPolar(acVoltageReading!, 'V')
                      : '— V',
                  style: engineeringTextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    color: tokens.emphasis,
                  ),
                ),
              ),
              if (acVoltageReading != null)
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    '${formatComplexRect(acVoltageReading!, significantDigits: 3)} V • RMS ${formatAcRms(acVoltageReading!, 'V')}',
                    style: engineeringTextStyle(
                      fontSize: 11.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildProbeSlotChips(tokens, showGroundFallback: true),
            const SizedBox(height: AppSpacing.xs),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                voltageReading != null ? formatVoltage(voltageReading!) : '— V',
                style: engineeringTextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: tokens.emphasis,
                ),
              ),
            ),
          ],
        );

      case MultimeterMode.thevenin:
        if (isAcMode) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildProbeSlotChips(tokens, showGroundFallback: false),
              const SizedBox(height: AppSpacing.xs),
              if (theveninError != null)
                Text(
                  theveninError!,
                  style: TextStyle(fontSize: 12, color: tokens.error),
                )
              else if (acTheveninResult != null) ...[
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    _MiniMetric(
                      label: 'Vth',
                      value: acTheveninResult!.vth == null
                          ? 'تعریف‌نشده'
                          : formatAcPhasorPolar(acTheveninResult!.vth!, 'V'),
                    ),
                    _MiniMetric(
                      label: 'Zth',
                      value: formatAcImpedance(acTheveninResult!.zth),
                    ),
                    _MiniMetric(
                      label: 'Isc',
                      value: acTheveninResult!.isc == null
                          ? 'تعریف‌نشده'
                          : formatAcPhasorPolar(acTheveninResult!.isc!, 'A'),
                    ),
                    if (acTheveninResult!.zLoad != null &&
                        acTheveninResult!.pMax != null)
                      _MiniMetric(
                        label: 'Z_L',
                        value: formatAcImpedance(acTheveninResult!.zLoad),
                      ),
                    if (acTheveninResult!.zLoad != null &&
                        acTheveninResult!.pMax != null)
                      _MiniMetric(
                        label: 'P_max',
                        value: formatPower(acTheveninResult!.pMax!),
                      ),
                  ],
                ),
              ] else
                Text(
                  'پین مثبت (+) و منفی (−) پورت را روی مدار لمس کنید.',
                  style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildProbeSlotChips(tokens, showGroundFallback: false),
            const SizedBox(height: AppSpacing.xs),
            if (theveninError != null)
              Text(
                theveninError!,
                style: TextStyle(fontSize: 12, color: tokens.error),
              )
            else if (theveninResult != null)
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  _MiniMetric(
                    label: 'Vth',
                    value: theveninResult!.vth == null
                        ? 'تعریف‌نشده'
                        : formatVoltage(theveninResult!.vth!),
                  ),
                  _MiniMetric(
                    label: 'Rth',
                    value: theveninResult!.rth == null
                        ? 'تعریف‌نشده'
                        : formatResistance(theveninResult!.rth!),
                  ),
                  _MiniMetric(
                    label: 'Isc',
                    value: theveninResult!.isc == null
                        ? 'تعریف‌نشده'
                        : formatCurrent(theveninResult!.isc!),
                  ),
                ],
              )
            else
              Text(
                'پین مثبت (+) و منفی (−) پورت را روی مدار لمس کنید.',
                style: TextStyle(fontSize: 12, color: tokens.inkMuted),
              ),
          ],
        );

      case MultimeterMode.current:
        if (isAcMode && tappedPart != null && acPartCurrent != null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      'I(${tappedPart!.id}) = ${formatAcPhasorPolar(acPartCurrent!, 'A')}',
                      style: engineeringTextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: tokens.emphasis,
                      ),
                    ),
                  ),
                  Directionality(
                    textDirection: tappedPart!.type == PartType.opamp
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    child: Text(
                      tappedPart!.type == PartType.opamp
                          ? 'خروجی از پایه‌ی out'
                          : '(${tappedPart!.type.pinNames[0]} → ${tappedPart!.type.pinNames[1]})',
                      style: engineeringTextStyle(
                        fontSize: 12,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  '${formatComplexRect(acPartCurrent!, significantDigits: 3)} A • RMS ${formatAcRms(acPartCurrent!, 'A')}',
                  style: engineeringTextStyle(
                    fontSize: 11.5,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
            ],
          );
        }
        if (isAcMode && isWireTap) {
          if (acWireCurrent == null) {
            return Text(
              'جریان این قطعه سیم یکتا نیست. برای ذخیره، خود المان را لمس کنید.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.warning,
              ),
            );
          }
          final series = tappedSeriesElement;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  acWireCurrent!.isZero
                      ? '0 A'
                      : formatAcPhasorPolar(acWireCurrent!.current, 'A'),
                  style: engineeringTextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: tokens.emphasis,
                  ),
                ),
              ),
              if (!acWireCurrent!.isZero)
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    '${formatComplexRect(acWireCurrent!.current, significantDigits: 3)} A • RMS ${formatAcRms(acWireCurrent!.current, 'A')}',
                    style: engineeringTextStyle(
                      fontSize: 11.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              if (series != null)
                Text(
                  series.partType == PartType.opamp
                      ? 'سری با ${series.elementId} (خروجی از پایه‌ی out)'
                      : 'سری با ${series.elementId} (جهت مرجع: ${series.partType.pinNames[0]} → ${series.partType.pinNames[1]})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.primary,
                  ),
                )
              else
                Text(
                  'برای ذخیره، خود المان را لمس کنید',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.warning,
                  ),
                ),
            ],
          );
        }
        if (tappedPart != null && tappedPartCurrent != null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      'I(${tappedPart!.id}) = ${formatCurrent(tappedPartCurrent!)}',
                      style: engineeringTextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: tokens.emphasis,
                      ),
                    ),
                  ),
                  Directionality(
                    textDirection: tappedPart!.type == PartType.opamp
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    child: Text(
                      tappedPart!.type == PartType.opamp
                          ? 'خروجی از پایه‌ی out'
                          : '(${tappedPart!.type.pinNames[0]} → ${tappedPart!.type.pinNames[1]})',
                      style: engineeringTextStyle(
                        fontSize: 12,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
              if (isNegativeCurrent(tappedPartCurrent!))
                Text(
                  kNegativeCurrentNote,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.warning,
                  ),
                ),
            ],
          );
        }
        if (isWireTap) {
          if (tappedWireCurrent == null) {
            return Text(
              'جریان این قطعه سیم یکتا نیست. برای ذخیره، خود المان را لمس کنید.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.warning,
              ),
            );
          }
          final series = tappedSeriesElement;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  formatCurrent(tappedWireCurrent!.current),
                  style: engineeringTextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: tokens.emphasis,
                  ),
                ),
              ),
              if (series != null)
                Text(
                  series.partType == PartType.opamp
                      ? 'سری با ${series.elementId} (خروجی از پایه‌ی out)'
                      : 'سری با ${series.elementId} (جهت مرجع: ${series.partType.pinNames[0]} → ${series.partType.pinNames[1]})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.primary,
                  ),
                )
              else
                Text(
                  'برای ذخیره، خود المان را لمس کنید',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.warning,
                  ),
                ),
            ],
          );
        }
        return Text(
          'یک المان یا سیم را برای اندازه‌گیری جریان لمس کنید.',
          style: TextStyle(fontSize: 12, color: tokens.inkMuted),
        );

      case MultimeterMode.power:
        if (isAcMode && tappedPart != null && acPartPower != null) {
          final cls = classifyAcPower(acPartPower!);
          final badgeColor = cls.isNeutral
              ? tokens.inkMuted
              : (cls.isSource ? tokens.success : tokens.warning);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      'S(${tappedPart!.id}) = ${formatAcPowerBreakdown(acPartPower!)}',
                      style: engineeringTextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: tokens.emphasis,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppRadius.capsule),
                    ),
                    child: Text(
                      cls.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: badgeColor,
                      ),
                    ),
                  ),
                ],
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  '|S| = ${formatEngineering(acPartPower!.abs, 'VA', significantDigits: 3)}',
                  style: engineeringTextStyle(
                    fontSize: 11.5,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
            ],
          );
        }
        if (tappedPart != null && tappedPartPower != null) {
          final p = cleanZero(tappedPartPower!);
          final status = p.abs() < 1e-12
              ? 'خنثی'
              : (p > 0 ? 'مصرف‌کننده' : 'تولیدکننده');
          final statusColor = p.abs() < 1e-12
              ? tokens.inkMuted
              : (p > 0 ? tokens.warning : tokens.success);
          return Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  'P(${tappedPart!.id}) = ${formatPower(p)}',
                  style: engineeringTextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: tokens.emphasis,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppRadius.capsule),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          );
        }
        return Text(
          'یک المان را برای اندازه‌گیری توان لمس کنید.',
          style: TextStyle(fontSize: 12, color: tokens.inkMuted),
        );
    }
  }

  Widget _buildProbeSlotChips(
    AppTokens tokens, {
    required bool showGroundFallback,
  }) {
    final redLabel = redPin != null ? formatPinRef(redPin!) : '—';
    final blackText = blackPin != null
        ? formatPinRef(blackPin!)
        : (showGroundFallback && effectiveBlackPin != null
              ? '${formatPinRef(effectiveBlackPin!)} (GND)'
              : '—');
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        _ProbeSlotChip(
          key: const Key('probe_slot_red'),
          symbol: '+',
          label: redLabel,
          dotColor: tokens.probeRed,
          selected: activeProbeSlot == ActiveProbeSlot.red,
          onTap: () => onActiveProbeSlotChanged(ActiveProbeSlot.red),
        ),
        _ProbeSlotChip(
          key: const Key('probe_slot_black'),
          symbol: '−',
          label: blackText,
          dotColor: tokens.probeBlack,
          selected: activeProbeSlot == ActiveProbeSlot.black,
          onTap: () => onActiveProbeSlotChanged(ActiveProbeSlot.black),
        ),
      ],
    );
  }
}

class _ProbeSlotChip extends StatelessWidget {
  const _ProbeSlotChip({
    super.key,
    required this.symbol,
    required this.label,
    required this.dotColor,
    required this.selected,
    required this.onTap,
  });

  final String symbol;
  final String label;
  final Color dotColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Material(
      color: selected ? tokens.emphasis : tokens.surfaceAlt,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? tokens.emphasis : tokens.outline,
          width: 1,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: tokens.probeHalo, width: 1.5),
                ),
                alignment: Alignment.center,
                child: Text(
                  symbol,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: tokens.probeHalo,
                    height: 1.0,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  label,
                  style: engineeringTextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? tokens.onEmphasis : tokens.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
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
          '$label = $value',
          style: engineeringTextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: tokens.ink,
          ),
        ),
      ),
    );
  }
}
