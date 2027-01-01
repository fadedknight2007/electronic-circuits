import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../state/circuit_analysis.dart';
import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/typography.dart';
import 'error_banner.dart';

class ExplanationPanel extends StatelessWidget {
  const ExplanationPanel({
    super.key,
    required this.analysis,
    this.activeStepIndex,
    this.onStepSelected,
  });

  final CircuitAnalysisResult analysis;
  final int? activeStepIndex;
  final void Function(int? index, ExplainStep? step)? onStepSelected;

  @override
  Widget build(BuildContext context) {
    if (!analysis.isValid) {
      return ListView(
        key: const PageStorageKey<String>('explanation_panel_scroll'),
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          ErrorBanner(
            title: analysis.errorTitle ?? 'حل تشریحی در دسترس نیست',
            message: analysis.errorMessage ?? '',
            involvedIds: analysis.involvedIds,
          ),
        ],
      );
    }

    if (analysis.mode == AnalysisMode.ac) {
      final acExp = analysis.acExplanation;
      if (acExp == null) {
        final err = analysis.explainError;
        final info = err != null ? describeCircuitError(err) : null;
        return ListView(
          key: const PageStorageKey<String>('explanation_panel_scroll'),
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            ErrorBanner(
              title: info?.title ?? 'توضیح گام‌به‌گام در دسترس نیست',
              message: info?.message ?? 'توضیح فازوری برای این مدار موجود نیست.',
              involvedIds: info?.involvedIds ?? const [],
            ),
          ],
        );
      }
      return AcExplanationStepsList(
        explanation: acExp,
        groundNode: analysis.netlist?.ground ?? '0',
        positiveFeedbackIds: analysis.positiveFeedbackIds,
      );
    }

    return ExplanationStepsList(
      steps: analysis.explanation!.steps,
      groundNode: analysis.netlist?.ground ?? '0',
      activeStepIndex: activeStepIndex,
      onStepSelected: onStepSelected,
      positiveFeedbackIds: analysis.positiveFeedbackIds,
    );
  }
}

/// Reusable list of educational [ExplainStep] cards used both in the main
/// [ExplanationPanel] and inside Thevenin/Norton auxiliary circuit modals.
class ExplanationStepsList extends StatefulWidget {
  const ExplanationStepsList({
    super.key,
    required this.steps,
    this.groundNode = '0',
    this.activeStepIndex,
    this.onStepSelected,
    this.positiveFeedbackIds = const {},
    this.shrinkWrap = false,
    this.physics,
    this.padding = const EdgeInsets.all(14),
  });

  final List<ExplainStep> steps;
  final String groundNode;
  final int? activeStepIndex;
  final void Function(int? index, ExplainStep? step)? onStepSelected;
  final Set<String> positiveFeedbackIds;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final EdgeInsetsGeometry padding;

  @override
  State<ExplanationStepsList> createState() => _ExplanationStepsListState();
}

class _ExplanationStepsListState extends State<ExplanationStepsList> {
  final Set<int> _expandedIndices = {};
  final List<GlobalKey> _stepKeys = [];

  @override
  void initState() {
    super.initState();
    _syncKeys();
    for (var i = 0; i < widget.steps.length; i++) {
      final kind = widget.steps[i].kind;
      if (kind == StepKind.dcSteadyState ||
          kind == StepKind.kcl ||
          kind == StepKind.supernode ||
          kind == StepKind.constraint ||
          kind == StepKind.opampIdeal ||
          kind == StepKind.opampOutput ||
          i == 0) {
        _expandedIndices.add(i);
      }
    }
    if (widget.activeStepIndex != null) {
      _expandedIndices.add(widget.activeStepIndex!);
    }
  }

  @override
  void didUpdateWidget(covariant ExplanationStepsList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.steps.length != widget.steps.length) {
      _syncKeys();
    }
    if (widget.activeStepIndex != null &&
        widget.activeStepIndex != oldWidget.activeStepIndex) {
      final idx = widget.activeStepIndex!;
      if (idx >= 0 && idx < _stepKeys.length) {
        _expandedIndices.add(idx);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = _stepKeys[idx].currentContext;
          if (ctx != null && mounted) {
            Scrollable.ensureVisible(
              ctx,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: 0.15,
            );
          }
        });
      }
    }
  }

  void _syncKeys() {
    _stepKeys
      ..clear()
      ..addAll(List.generate(widget.steps.length, (_) => GlobalKey()));
  }

  void _goToStep(int index) {
    final cb = widget.onStepSelected;
    if (cb == null) return;
    if (index < 0 || index >= widget.steps.length) return;
    setState(() => _expandedIndices.add(index));
    cb(index, widget.steps[index]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _stepKeys[index].currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: 0.15,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final showNavigation =
        widget.onStepSelected != null && widget.steps.isNotEmpty;
    final activeIdx = widget.activeStepIndex;
    final total = widget.steps.length;

    final listView = ListView.separated(
      key: const PageStorageKey<String>('explanation_steps_scroll'),
      padding: widget.padding,
      shrinkWrap: widget.shrinkWrap,
      physics: widget.physics,
      itemCount: widget.steps.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        final step = widget.steps[index];
        final isActive = showNavigation && index == activeIdx;
        final isExpanded = _expandedIndices.contains(index);

        return Material(
          key: _stepKeys[index],
          color: isActive
              ? tokens.stepHighlight.withValues(alpha: 0.08)
              : tokens.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
            side: BorderSide(
              color: isActive ? tokens.stepHighlight : tokens.outline,
              width: isActive ? 1.5 : 1.0,
            ),
          ),
          child: ExpansionTile(
            key: PageStorageKey<String>('explain_step_$index'),
            initiallyExpanded: isExpanded,
            tilePadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 2,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.md,
            ),
            shape: const Border(),
            collapsedShape: const Border(),
            onExpansionChanged: (expanded) {
              setState(() {
                if (expanded) {
                  _expandedIndices.add(index);
                } else {
                  _expandedIndices.remove(index);
                }
              });
              if (showNavigation) {
                if (expanded) {
                  widget.onStepSelected!(index, step);
                } else if (isActive) {
                  widget.onStepSelected!(null, null);
                }
              }
            },
            leading: CircleAvatar(
              radius: 15,
              backgroundColor: isActive
                  ? tokens.stepHighlight
                  : tokens.surfaceAlt,
              foregroundColor: isActive ? tokens.onPrimary : tokens.ink,
              child: Text(
                '${index + 1}',
                style: engineeringTextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            title: Text(
              stepKindTitle(step.kind),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: tokens.ink,
              ),
            ),
            subtitle: Text(
              stepKindDescription(step.kind),
              style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
            ),
            children: [
              if (step.nodes.isNotEmpty || step.elements.isNotEmpty) ...[
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final node in step.nodes)
                        _TagChip(
                          label: node == widget.groundNode
                              ? 'GND ($node)'
                              : 'N$node',
                          color: tokens.primary,
                        ),
                      for (final el in step.elements)
                        _TagChip(label: el, color: tokens.accent),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm + 2),
              ],
              if (step.equations.isEmpty)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    step.kind == StepKind.results
                        ? 'مقادیر عددی در تب «نتایج» قابل مشاهده است.'
                        : 'این مرحله ساختار توپولوژیکی مدار را مشخص می‌کند.',
                    style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
                  ),
                )
              else
                Column(
                  children: [
                    for (var eqIdx = 0; eqIdx < step.equations.length; eqIdx++)
                      Container(
                        key: PageStorageKey<String>(
                          'explain_step_${index}_eq_$eqIdx',
                        ),
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.surfaceAlt,
                          borderRadius: BorderRadius.circular(
                            AppRadius.iconBox,
                          ),
                          border: Border.all(color: tokens.outline),
                        ),
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: SelectableText(
                            formatEquation(step.equations[eqIdx]),
                            style: engineeringTextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: tokens.ink,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              if (step.kind == StepKind.opampIdeal &&
                  step.elements.any(widget.positiveFeedbackIds.contains))
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: AppSpacing.xs),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadius.iconBox),
                    border: Border.all(
                      color: tokens.warning.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    'هشدار: فیدبک مثبت تشخیص داده شد؛ این جواب ریاضی در مدار واقعی پایدار نیست.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: tokens.warning,
                    ),
                  ),
                ),
              if (showNavigation) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: () => widget.onStepSelected!(
                      isActive ? null : index,
                      isActive ? null : step,
                    ),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: isActive
                          ? tokens.stepHighlight
                          : tokens.inkMuted,
                    ),
                    icon: Icon(
                      isActive
                          ? Icons.visibility_off_outlined
                          : Icons.highlight_alt_rounded,
                      size: 16,
                    ),
                    label: Text(
                      isActive
                          ? 'لغو هایلایت روی طرحواره'
                          : 'نمایش روی طرحواره',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );

    if (!showNavigation) {
      return listView;
    }

    final current = activeIdx ?? -1;
    final canPrev = current > 0;
    final canNext = current < total - 1;
    final counterText = activeIdx != null
        ? '${activeIdx + 1} / $total'
        : '— / $total';

    return Column(
      children: [
        Expanded(child: listView),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: tokens.surface,
            border: Border(top: BorderSide(color: tokens.outline)),
          ),
          child: Row(
            children: [
              TextButton.icon(
                key: const Key('step_prev_button'),
                onPressed: canPrev ? () => _goToStep(current - 1) : null,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: tokens.ink,
                  disabledForegroundColor: tokens.inkMuted.withValues(
                    alpha: 0.45,
                  ),
                ),
                icon: const Icon(Icons.chevron_right_rounded, size: 20),
                label: const Text('قبلی'),
              ),
              Expanded(
                child: Center(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      counterText,
                      key: const Key('step_counter_label'),
                      style: engineeringTextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                ),
              ),
              TextButton.icon(
                key: const Key('step_next_button'),
                onPressed: canNext
                    ? () => _goToStep(current < 0 ? 0 : current + 1)
                    : null,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: tokens.ink,
                  disabledForegroundColor: tokens.inkMuted.withValues(
                    alpha: 0.45,
                  ),
                ),
                icon: const Icon(Icons.chevron_left_rounded, size: 20),
                label: const Text('بعدی'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppRadius.capsule),
        ),
        child: Text(
          label,
          style: engineeringTextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    );
  }
}

class AcExplanationStepsList extends StatelessWidget {
  const AcExplanationStepsList({
    super.key,
    required this.explanation,
    required this.groundNode,
    this.positiveFeedbackIds = const {},
  });

  final AcExplanation explanation;
  final String groundNode;
  final Set<String> positiveFeedbackIds;

  bool _shouldExpand(AcStepKind kind, int index) =>
      index == 0 ||
      kind == AcStepKind.phasorTransform ||
      kind == AcStepKind.kcl ||
      kind == AcStepKind.supernode ||
      kind == AcStepKind.constraint ||
      kind == AcStepKind.opampIdeal ||
      kind == AcStepKind.opampOutput;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final steps = explanation.steps;
    return ListView.separated(
      key: const PageStorageKey<String>('ac_explanation_steps_scroll'),
      padding: const EdgeInsets.all(14),
      itemCount: steps.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        final step = steps[index];
        return Material(
          color: tokens.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
            side: BorderSide(color: tokens.outline, width: 1.0),
          ),
          child: ExpansionTile(
            key: PageStorageKey<String>('ac_explain_step_$index'),
            initiallyExpanded: _shouldExpand(step.kind, index),
            tilePadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 2,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.md,
            ),
            shape: const Border(),
            collapsedShape: const Border(),
            leading: CircleAvatar(
              radius: 15,
              backgroundColor: tokens.surfaceAlt,
              foregroundColor: tokens.ink,
              child: Text(
                '${index + 1}',
                style: engineeringTextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            title: Text(
              acStepKindTitle(step.kind),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: tokens.ink,
              ),
            ),
            subtitle: Text(
              acStepKindDescription(step.kind),
              style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
            ),
            children: [
              if (step.nodes.isNotEmpty || step.elements.isNotEmpty) ...[
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final node in step.nodes)
                        _TagChip(
                          label: node == groundNode ? 'GND ($node)' : 'N$node',
                          color: tokens.primary,
                        ),
                      for (final el in step.elements)
                        _TagChip(label: el, color: tokens.accent),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm + 2),
              ],
              if (step.impedances.isNotEmpty || step.phasorSources.isNotEmpty)
                Column(
                  children: [
                    for (var i = 0; i < step.impedances.length; i++)
                      _EquationBox(
                        key: PageStorageKey<String>(
                          'ac_step_${index}_imp_$i',
                        ),
                        text: formatImpedanceEntry(step.impedances[i]),
                        tokens: tokens,
                      ),
                    for (var i = 0; i < step.phasorSources.length; i++)
                      _EquationBox(
                        key: PageStorageKey<String>(
                          'ac_step_${index}_src_$i',
                        ),
                        text: formatPhasorSourceEntry(step.phasorSources[i]),
                        tokens: tokens,
                      ),
                  ],
                ),
              for (var eqIdx = 0; eqIdx < step.equations.length; eqIdx++)
                _EquationBox(
                  key: PageStorageKey<String>(
                    'ac_explain_step_${index}_eq_$eqIdx',
                  ),
                  text: formatAcEquation(step.equations[eqIdx]),
                  tokens: tokens,
                ),
              if (step.kind == AcStepKind.opampIdeal &&
                  step.elements.any(positiveFeedbackIds.contains))
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: AppSpacing.xs),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadius.iconBox),
                    border: Border.all(
                      color: tokens.warning.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    'هشدار: فیدبک مثبت تشخیص داده شد؛ این جواب ریاضی در مدار واقعی پایدار نیست.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: tokens.warning,
                    ),
                  ),
                ),
              if (step.kind == AcStepKind.results)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    'فازور ولتاژ گره‌ها و توان مختلط المان‌ها محاسبه شد.',
                    style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _EquationBox extends StatelessWidget {
  const _EquationBox({
    super.key,
    required this.text,
    required this.tokens,
  });

  final String text;
  final AppTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadius.iconBox),
        border: Border.all(color: tokens.outline),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SelectableText(
          text,
          style: engineeringTextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: tokens.ink,
            height: 1.4,
          ),
        ),
      ),
    );
  }
}
