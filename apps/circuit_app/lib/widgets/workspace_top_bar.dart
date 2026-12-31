import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Compact RTL workspace top bar replacing the legacy AppBar actions and info strip.
class WorkspaceTopBar extends StatelessWidget implements PreferredSizeWidget {
  const WorkspaceTopBar({
    super.key,
    required this.presetTitle,
    required this.presetCategory,
    required this.isCustomEdited,
    this.savedCircuitName,
    this.hasSavedCircuit = false,
    this.hasUnsavedChanges = false,
    required this.canUndo,
    required this.canRedo,
    required this.onOpenMenu,
    required this.onUndo,
    required this.onRedo,
    required this.onSave,
  });

  final String presetTitle;
  final String presetCategory;
  final bool isCustomEdited;
  final String? savedCircuitName;
  final bool hasSavedCircuit;
  final bool hasUnsavedChanges;
  final bool canUndo;
  final bool canRedo;
  final VoidCallback onOpenMenu;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onSave;

  static const double barHeight = 64.0;

  @override
  Size get preferredSize => const Size.fromHeight(barHeight);

  String get _title {
    if (savedCircuitName != null) return savedCircuitName!;
    if (isCustomEdited) return 'مدار سفارشی';
    return presetTitle;
  }

  String get _status {
    if (savedCircuitName != null) {
      return hasUnsavedChanges ? 'تغییرات ذخیره‌نشده' : 'ذخیره‌شده';
    }
    if (isCustomEdited) return 'مدار سفارشی';
    return presetCategory;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final showUnsavedStatus = savedCircuitName != null && hasUnsavedChanges;
    final showUnsavedDot = hasUnsavedChanges && hasSavedCircuit;

    final buttonStyle = IconButton.styleFrom(
      minimumSize: const Size(48, 48),
      fixedSize: const Size(48, 48),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    return Material(
      color: tokens.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: tokens.outline, width: 1)),
        ),
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: barHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'منو',
                    icon: const Icon(Icons.menu_rounded, size: 22),
                    color: tokens.ink,
                    style: buttonStyle,
                    onPressed: onOpenMenu,
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _title,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.ink,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            _status,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: showUnsavedStatus
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: showUnsavedStatus
                                  ? tokens.warning
                                  : tokens.inkMuted,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'واگرد (Undo)',
                    icon: const Icon(Icons.undo_rounded, size: 21),
                    color: canUndo
                        ? tokens.ink
                        : tokens.inkMuted.withValues(alpha: 0.45),
                    style: buttonStyle,
                    onPressed: canUndo ? onUndo : null,
                  ),
                  IconButton(
                    tooltip: 'ازنو (Redo)',
                    icon: const Icon(Icons.redo_rounded, size: 21),
                    color: canRedo
                        ? tokens.ink
                        : tokens.inkMuted.withValues(alpha: 0.45),
                    style: buttonStyle,
                    onPressed: canRedo ? onRedo : null,
                  ),
                  IconButton(
                    tooltip: 'ذخیره',
                    style: buttonStyle,
                    onPressed: onSave,
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(Icons.save_rounded, size: 21, color: tokens.ink),
                        if (showUnsavedDot)
                          Positioned(
                            top: -2,
                            right: -2,
                            child: Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: tokens.warning,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: tokens.surface,
                                  width: 1.4,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
