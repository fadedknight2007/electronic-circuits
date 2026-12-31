import 'package:material_ui/material_ui.dart';

import '../data/sample_circuits.dart';
import '../theme/app_tokens.dart';

/// Scrollable RTL navigation drawer holding presets, library, camera scan,
/// query manager, JSON I/O, view toggles, theme selector, and clear action.
class WorkspaceDrawer extends StatelessWidget {
  const WorkspaceDrawer({
    super.key,
    required this.selectedPresetIndex,
    required this.hasCustomEdits,
    required this.showReferenceArrows,
    required this.showNodeBadges,
    this.showSmartProbe = true,
    required this.themeMode,
    required this.onSelectPreset,
    required this.onOpenLibrary,
    required this.onOpenVisionScan,
    required this.onOpenQueryManager,
    required this.onOpenJsonIo,
    required this.onToggleReferenceArrows,
    required this.onToggleNodeBadges,
    this.onToggleSmartProbe,
    required this.onThemeModeChanged,
    required this.onClearCircuit,
  });

  final int selectedPresetIndex;
  final bool hasCustomEdits;
  final bool showReferenceArrows;
  final bool showNodeBadges;
  final bool showSmartProbe;
  final ThemeMode themeMode;
  final ValueChanged<int> onSelectPreset;
  final VoidCallback onOpenLibrary;
  final VoidCallback onOpenVisionScan;
  final VoidCallback onOpenQueryManager;
  final VoidCallback onOpenJsonIo;
  final VoidCallback onToggleReferenceArrows;
  final VoidCallback onToggleNodeBadges;
  final VoidCallback? onToggleSmartProbe;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final VoidCallback onClearCircuit;

  void _runAfterClose(BuildContext context, VoidCallback action) {
    Navigator.of(context).pop();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final colorScheme = Theme.of(context).colorScheme;

    return Drawer(
      backgroundColor: tokens.surface,
      surfaceTintColor: Colors.transparent,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.md,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: tokens.emphasis,
                        borderRadius: BorderRadius.circular(AppRadius.iconBox),
                      ),
                      child: Icon(
                        Icons.electrical_services_rounded,
                        color: tokens.onEmphasis,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Text(
                        'تحلیلگر آموزشی مدارهای الکتریکی',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: tokens.ink,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(color: tokens.outline, height: 1),
              const _SectionHeader(title: 'مدارهای نمونه'),
              for (var i = 0; i < sampleCircuits.length; i++)
                _PresetTile(
                  preset: sampleCircuits[i],
                  isSelected: !hasCustomEdits && i == selectedPresetIndex,
                  onTap: () => _runAfterClose(context, () => onSelectPreset(i)),
                ),
              const SizedBox(height: AppSpacing.xs),
              Divider(color: tokens.outline, height: 1),
              const SizedBox(height: AppSpacing.xs),
              ListTile(
                minVerticalPadding: AppSpacing.md,
                leading: Icon(Icons.folder_open_rounded, color: tokens.primary),
                title: Text(
                  'مدارهای ذخیره‌شده',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: tokens.ink,
                  ),
                ),
                onTap: () => _runAfterClose(context, onOpenLibrary),
              ),
              ListTile(
                minVerticalPadding: AppSpacing.md,
                leading: Icon(
                  Icons.document_scanner_outlined,
                  color: tokens.primary,
                ),
                title: Text(
                  'اسکن آزمایشی با دوربین (بتا)',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: tokens.ink,
                  ),
                ),
                onTap: () => _runAfterClose(context, onOpenVisionScan),
              ),
              ListTile(
                minVerticalPadding: AppSpacing.md,
                leading: Icon(
                  Icons.manage_search_rounded,
                  color: tokens.inkMuted,
                ),
                title: Text(
                  'مدیریت پرسش‌ها',
                  style: TextStyle(color: tokens.ink),
                ),
                onTap: () => _runAfterClose(context, onOpenQueryManager),
              ),
              ListTile(
                minVerticalPadding: AppSpacing.md,
                leading: Icon(
                  Icons.data_object_rounded,
                  color: tokens.inkMuted,
                ),
                title: Text(
                  'ورود / خروج JSON',
                  style: TextStyle(color: tokens.ink),
                ),
                onTap: () => _runAfterClose(context, onOpenJsonIo),
              ),
              const SizedBox(height: AppSpacing.xs),
              Divider(color: tokens.outline, height: 1),
              const _SectionHeader(title: 'نمایش'),
              ListTile(
                minVerticalPadding: AppSpacing.sm,
                leading: Icon(
                  showReferenceArrows
                      ? Icons.trending_flat_rounded
                      : Icons.horizontal_rule_rounded,
                  color: showReferenceArrows ? tokens.primary : tokens.inkMuted,
                ),
                title: Text(
                  showReferenceArrows
                      ? 'مخفی کردن پیکان‌های مرجع'
                      : 'نمایش پیکان‌های مرجع',
                  style: TextStyle(color: tokens.ink, fontSize: 13.5),
                ),
                trailing: Switch(
                  value: showReferenceArrows,
                  onChanged: (_) =>
                      _runAfterClose(context, onToggleReferenceArrows),
                ),
                onTap: () => _runAfterClose(context, onToggleReferenceArrows),
              ),
              ListTile(
                minVerticalPadding: AppSpacing.sm,
                leading: Icon(
                  showNodeBadges
                      ? Icons.label_rounded
                      : Icons.label_off_outlined,
                  color: showNodeBadges ? tokens.primary : tokens.inkMuted,
                ),
                title: Text(
                  showNodeBadges
                      ? 'مخفی کردن ولتاژ گره‌ها'
                      : 'نمایش ولتاژ گره‌ها',
                  style: TextStyle(color: tokens.ink, fontSize: 13.5),
                ),
                trailing: Switch(
                  value: showNodeBadges,
                  onChanged: (_) => _runAfterClose(context, onToggleNodeBadges),
                ),
                onTap: () => _runAfterClose(context, onToggleNodeBadges),
              ),
              if (onToggleSmartProbe != null)
                ListTile(
                  minVerticalPadding: AppSpacing.sm,
                  leading: Icon(
                    Icons.ads_click_rounded,
                    color: showSmartProbe ? tokens.primary : tokens.inkMuted,
                  ),
                  title: Text(
                    'پیش‌نمایش هوشمند',
                    style: TextStyle(color: tokens.ink, fontSize: 13.5),
                  ),
                  trailing: Switch(
                    value: showSmartProbe,
                    onChanged: (_) =>
                        _runAfterClose(context, onToggleSmartProbe!),
                  ),
                  onTap: () => _runAfterClose(context, onToggleSmartProbe!),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'پوسته',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    SegmentedButton<ThemeMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment<ThemeMode>(
                          value: ThemeMode.system,
                          label: Text('سیستم', style: TextStyle(fontSize: 12)),
                        ),
                        ButtonSegment<ThemeMode>(
                          value: ThemeMode.light,
                          label: Text('روشن', style: TextStyle(fontSize: 12)),
                        ),
                        ButtonSegment<ThemeMode>(
                          value: ThemeMode.dark,
                          label: Text('تاریک', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                      selected: {themeMode},
                      onSelectionChanged: onThemeModeChanged == null
                          ? null
                          : (selection) => onThemeModeChanged!(selection.first),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Divider(color: tokens.outline, height: 1),
              const SizedBox(height: AppSpacing.xs),
              ListTile(
                minVerticalPadding: AppSpacing.md,
                leading: Icon(
                  Icons.layers_clear_outlined,
                  color: colorScheme.error,
                ),
                title: Text(
                  'پاک کردن مدار',
                  style: TextStyle(
                    color: colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () => _runAfterClose(context, onClearCircuit),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.xs,
      ),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: tokens.inkMuted,
        ),
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.preset,
    required this.isSelected,
    required this.onTap,
  });

  final CircuitPreset preset;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 2,
      ),
      child: Material(
        color: isSelected
            ? tokens.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          selected: isSelected,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 2,
          ),
          leading: Icon(
            isSelected ? Icons.check_circle_rounded : Icons.schema_outlined,
            size: 20,
            color: isSelected ? tokens.primary : tokens.inkMuted,
          ),
          title: Text(
            preset.title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              color: isSelected ? tokens.primary : tokens.ink,
            ),
          ),
          subtitle: Text(
            preset.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: tokens.inkMuted,
              height: 1.35,
            ),
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}
