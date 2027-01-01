import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/typography.dart';

/// Floating selection capsule overlaid above the tool dock for a selected part
/// or wire. Does not affect the underlying canvas layout size.
class SelectionCapsule extends StatelessWidget {
  const SelectionCapsule.part({
    super.key,
    required SchematicPart this._part,
    required this.onEdit,
    required this.onDelete,
    required this.onDismiss,
    this.onSwap,
    this.onRotate,
  }) : _wireIndex = null,
       _wireNode = null,
       _groundNode = '0';

  const SelectionCapsule.wire({
    super.key,
    required int this._wireIndex,
    String? nodeName,
    this._groundNode = '0',
    required this.onDelete,
    required this.onDismiss,
  }) : _part = null,
       _wireNode = nodeName,
       onEdit = null,
       onSwap = null,
       onRotate = null;

  final SchematicPart? _part;
  final int? _wireIndex;
  final String? _wireNode;
  final String _groundNode;
  final VoidCallback? onEdit;
  final VoidCallback? onSwap;
  final VoidCallback? onRotate;
  final VoidCallback onDelete;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);

    return Container(
      constraints: const BoxConstraints(maxWidth: 560),
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        boxShadow: tokens.capsuleShadow,
      ),
      child: _part != null
          ? _buildPartContent(context, _part)
          : _buildWireContent(context, _wireIndex!),
    );
  }

  Widget _buildPartContent(BuildContext context, SchematicPart part) {
    final tokens = AppTokens.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final valueText = formatPartValue(part.type, part.value);
    final labelText = partTypeShortLabel(part.type);
    final isMissingControl =
        part.type.controlKind != ControlKind.none && part.control == null;
    final specText = valueText.isEmpty ? part.id : '${part.id} · $valueText';

    final missingControlBadge = isMissingControl
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: tokens.warningContainer,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: tokens.warning.withValues(alpha: 0.45)),
            ),
            child: Text(
              'بدون کنترل',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: tokens.warning,
              ),
            ),
          )
        : null;

    final iconStyle = IconButton.styleFrom(
      minimumSize: const Size(48, 48),
      fixedSize: const Size(48, 48),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    final editButton = part.type != PartType.gnd && onEdit != null
        ? FilledButton.icon(
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('ویرایش'),
            style: FilledButton.styleFrom(
              backgroundColor: tokens.accent,
              foregroundColor: tokens.onAccent,
              minimumSize: const Size(48, 48),
              shape: const StadiumBorder(),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              textStyle: const TextStyle(
                fontFamily: kPersianFontFamily,
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
          )
        : null;

    final swapButton = onSwap != null
        ? IconButton(
            tooltip: 'جابه‌جایی پین‌ها (+ / −)',
            icon: const Icon(Icons.swap_horiz_rounded, size: 20),
            color: tokens.ink,
            onPressed: onSwap,
            style: iconStyle,
          )
        : null;

    final rotateButton = onRotate != null
        ? IconButton(
            tooltip: 'چرخش',
            icon: const Icon(Icons.rotate_right_rounded, size: 20),
            color: tokens.ink,
            onPressed: onRotate,
            style: iconStyle,
          )
        : null;

    final deleteButton = IconButton(
      tooltip: 'حذف المان',
      icon: Icon(Icons.delete_outline, size: 20, color: colorScheme.error),
      onPressed: onDelete,
      style: iconStyle,
    );

    final closeButton = IconButton(
      tooltip: 'بستن',
      icon: const Icon(Icons.close, size: 20),
      color: tokens.inkMuted,
      onPressed: onDismiss,
      style: iconStyle,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 460;
        if (!isCompact) {
          return Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  labelText,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    specText,
                    style: engineeringTextStyle(
                      fontWeight: FontWeight.w700,
                      color: tokens.primary,
                      fontSize: 13,
                    ),
                  ),
                ),
                if (missingControlBadge != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  missingControlBadge,
                ],
                const SizedBox(width: AppSpacing.md),
                if (editButton != null) ...[
                  editButton,
                  const SizedBox(width: AppSpacing.xs),
                ],
                ?swapButton,
                ?rotateButton,
                deleteButton,
                closeButton,
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.xs,
            AppSpacing.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: 2,
                      children: [
                        Text(
                          labelText,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.ink,
                          ),
                        ),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            specText,
                            style: engineeringTextStyle(
                              fontWeight: FontWeight.w700,
                              color: tokens.primary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        ?missingControlBadge,
                      ],
                    ),
                  ),
                  closeButton,
                ],
              ),
              Wrap(
                alignment: WrapAlignment.start,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [?editButton, ?swapButton, ?rotateButton, deleteButton],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWireContent(BuildContext context, int wireIndex) {
    final tokens = AppTokens.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final nodeLabel = _wireNode == null
        ? null
        : (_wireNode == _groundNode ? 'GND ($_wireNode)' : 'N$_wireNode');

    final iconStyle = IconButton.styleFrom(
      minimumSize: const Size(48, 48),
      fixedSize: const Size(48, 48),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xs,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timeline_rounded, size: 19, color: tokens.primary),
          const SizedBox(width: AppSpacing.sm),
          Text(
            'سیم',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: tokens.ink,
            ),
          ),
          if (nodeLabel != null) ...[
            const SizedBox(width: AppSpacing.sm),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: tokens.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  nodeLabel,
                  style: engineeringTextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: tokens.primary,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: AppSpacing.sm),
          IconButton(
            tooltip: 'حذف سیم',
            icon: Icon(
              Icons.delete_outline,
              size: 20,
              color: colorScheme.error,
            ),
            onPressed: onDelete,
            style: iconStyle,
          ),
          IconButton(
            tooltip: 'بستن',
            icon: const Icon(Icons.close, size: 20),
            color: tokens.inkMuted,
            onPressed: onDismiss,
            style: iconStyle,
          ),
        ],
      ),
    );
  }
}
