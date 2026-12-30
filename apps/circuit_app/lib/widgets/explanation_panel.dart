import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../state/circuit_analysis.dart';
import '../utils/equation_formatter.dart';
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
      return Padding(
        padding: const EdgeInsets.all(16),
        child: ErrorBanner(
          title: analysis.errorTitle ?? 'حل تشریحی در دسترس نیست',
          message: analysis.errorMessage ?? '',
          involvedIds: analysis.involvedIds,
        ),
      );
    }

    final steps = analysis.explanation!.steps;
    final colorScheme = Theme.of(context).colorScheme;

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: steps.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final step = steps[index];
        final isActive = index == activeStepIndex;
        final initiallyExpanded = step.kind == StepKind.kcl ||
            step.kind == StepKind.supernode ||
            step.kind == StepKind.constraint ||
            index == 0;

        return Material(
          color: isActive
              ? colorScheme.primaryContainer.withValues(alpha: 0.35)
              : colorScheme.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: isActive
                  ? colorScheme.primary
                  : colorScheme.outlineVariant,
              width: isActive ? 1.5 : 1.0,
            ),
          ),
          child: ExpansionTile(
            initiallyExpanded: initiallyExpanded,
            tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            shape: const Border(),
            collapsedShape: const Border(),
            onExpansionChanged: (expanded) {
              if (expanded) {
                onStepSelected?.call(index, step);
              } else if (isActive) {
                onStepSelected?.call(null, null);
              }
            },
            leading: CircleAvatar(
              radius: 14,
              backgroundColor:
                  isActive ? colorScheme.primary : colorScheme.secondaryContainer,
              foregroundColor: isActive
                  ? colorScheme.onPrimary
                  : colorScheme.onSecondaryContainer,
              child: Text(
                '${index + 1}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
            title: Text(
              stepKindTitle(step.kind),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
            ),
            subtitle: Text(
              stepKindDescription(step.kind),
              style: TextStyle(
                fontSize: 11.5,
                color: colorScheme.onSurfaceVariant,
              ),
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
                          label: node == '0' ? 'GND (0)' : 'N$node',
                          color: colorScheme.primary,
                        ),
                      for (final el in step.elements)
                        _TagChip(
                          label: el,
                          color: colorScheme.tertiary,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (step.equations.isEmpty)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    step.kind == StepKind.results
                        ? 'مقادیر عددی در تب «نتایج» قابل مشاهده است.'
                        : 'این مرحله ساختار توپولوژیکی مدار را مشخص می‌کند.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                Column(
                  children: [
                    for (final eq in step.equations)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: SelectableText(
                            formatEquation(eq),
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => onStepSelected?.call(
                    isActive ? null : index,
                    isActive ? null : step,
                  ),
                  icon: Icon(
                    isActive
                        ? Icons.visibility_off_outlined
                        : Icons.highlight_alt_rounded,
                    size: 16,
                  ),
                  label: Text(
                    isActive ? 'لغو هایلایت روی طرحواره' : 'نمایش روی طرحواره',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        );
      },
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: color,
            fontFamily: 'monospace',
          ),
        ),
      ),
    );
  }
}
