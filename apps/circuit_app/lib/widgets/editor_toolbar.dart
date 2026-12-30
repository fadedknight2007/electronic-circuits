import 'package:material_ui/material_ui.dart';

import 'schematic_canvas.dart';

class EditorToolbar extends StatelessWidget {
  const EditorToolbar({
    super.key,
    required this.activeTool,
    required this.onToolSelected,
    required this.canUndo,
    required this.onUndo,
    required this.onClear,
    required this.onImportExportJson,
    this.onManageQueries,
  });

  final EditorTool activeTool;
  final ValueChanged<EditorTool> onToolSelected;
  final bool canUndo;
  final VoidCallback onUndo;
  final VoidCallback onClear;
  final VoidCallback onImportExportJson;
  final VoidCallback? onManageQueries;

  static const List<(EditorTool, String, IconData)> _tools = [
    (EditorTool.select, 'انتخاب', Icons.near_me_outlined),
    (EditorTool.wire, 'سیم', Icons.timeline_rounded),
    (EditorTool.delete, 'حذف', Icons.delete_outline_rounded),
    (EditorTool.resistor, 'R مقاومت', Icons.waves_rounded),
    (EditorTool.voltageSource, 'V ولتاژ', Icons.battery_charging_full_rounded),
    (EditorTool.currentSource, 'I جریان', Icons.arrow_forward_rounded),
    (EditorTool.vcvs, 'VCVS', Icons.change_history_rounded),
    (EditorTool.vccs, 'VCCS', Icons.change_history_rounded),
    (EditorTool.ccvs, 'CCVS', Icons.change_history_rounded),
    (EditorTool.cccs, 'CCCS', Icons.change_history_rounded),
    (EditorTool.ground, 'زمین', Icons.power_input_rounded),
  ];

  String _hintFor(EditorTool tool) {
    switch (tool) {
      case EditorTool.select:
        return 'برای انتخاب یا ویرایش مقدار، روی یک المان کلیک کنید.';
      case EditorTool.wire:
        return 'برای رسم سیم عمودبرهم، روی دو نقطه شبکه کلیک کنید.';
      case EditorTool.delete:
        return 'برای حذف المان یا سیم، روی آن کلیک کنید.';
      case EditorTool.ground:
        return 'برای قرار دادن گره زمین (GND)، روی یک نقطه شبکه کلیک کنید.';
      case EditorTool.resistor:
      case EditorTool.voltageSource:
      case EditorTool.currentSource:
      case EditorTool.vcvs:
      case EditorTool.vccs:
      case EditorTool.ccvs:
      case EditorTool.cccs:
        return 'روی پین اول (+) و سپس پین دوم (−) در شبکه کلیک کنید.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer.withValues(alpha: 0.35),
        border: Border(
          bottom: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (tool, label, icon) in _tools)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            avatar: Icon(icon, size: 15),
                            label: Text(label, style: const TextStyle(fontSize: 11.5)),
                            selected: activeTool == tool,
                            onSelected: (_) => onToolSelected(tool),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                width: 1,
                height: 24,
                color: colorScheme.outlineVariant,
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'واگرد (Undo)',
                icon: const Icon(Icons.undo_rounded, size: 19),
                onPressed: canUndo ? onUndo : null,
                visualDensity: VisualDensity.compact,
              ),
              if (onManageQueries != null)
                IconButton(
                  tooltip: 'مدیریت پرسش‌ها',
                  icon: const Icon(Icons.manage_search_rounded, size: 19),
                  onPressed: onManageQueries,
                  visualDensity: VisualDensity.compact,
                ),
              IconButton(
                tooltip: 'ورود / خروج JSON',
                icon: const Icon(Icons.data_object_rounded, size: 19),
                onPressed: onImportExportJson,
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                tooltip: 'پاک کردن مدار',
                icon: Icon(
                  Icons.layers_clear_outlined,
                  size: 19,
                  color: colorScheme.error,
                ),
                onPressed: onClear,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _hintFor(activeTool),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
