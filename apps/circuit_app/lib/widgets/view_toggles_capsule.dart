import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Compact horizontal capsule of three 48x48 display toggle icons placed at
/// the top-left of the schematic canvas. Shares state directly with the drawer
/// switches.
class ViewTogglesCapsule extends StatelessWidget {
  const ViewTogglesCapsule({
    super.key,
    required this.showNodeBadges,
    required this.showReferenceArrows,
    required this.showSmartProbe,
    required this.onToggleNodeBadges,
    required this.onToggleReferenceArrows,
    required this.onToggleSmartProbe,
  });

  final bool showNodeBadges;
  final bool showReferenceArrows;
  final bool showSmartProbe;
  final VoidCallback onToggleNodeBadges;
  final VoidCallback onToggleReferenceArrows;
  final VoidCallback onToggleSmartProbe;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadius.capsule),
        border: Border.all(color: tokens.outline, width: 1),
        boxShadow: tokens.capsuleShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ViewToggleButton(
            key: const Key('view_toggle_voltages'),
            tooltip: 'نمایش ولتاژ گره‌ها روی طرحواره',
            toggled: showNodeBadges,
            icon: Icons.bolt_rounded,
            onPressed: onToggleNodeBadges,
          ),
          _ViewToggleButton(
            key: const Key('view_toggle_arrows'),
            tooltip: 'نمایش جهت مرجع و قطبیت',
            toggled: showReferenceArrows,
            icon: Icons.compare_arrows_rounded,
            onPressed: onToggleReferenceArrows,
          ),
          _ViewToggleButton(
            key: const Key('view_toggle_probe'),
            tooltip: 'پیش‌نمایش هوشمند',
            toggled: showSmartProbe,
            icon: Icons.touch_app_outlined,
            onPressed: onToggleSmartProbe,
          ),
        ],
      ),
    );
  }
}

class _ViewToggleButton extends StatelessWidget {
  const _ViewToggleButton({
    super.key,
    required this.tooltip,
    required this.toggled,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final bool toggled;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        toggled: toggled,
        label: tooltip,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Material(
            color: toggled ? tokens.emphasis : Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Center(
                child: Icon(
                  icon,
                  size: 20,
                  color: toggled ? tokens.onEmphasis : tokens.inkMuted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
