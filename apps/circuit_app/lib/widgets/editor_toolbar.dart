import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../utils/equation_formatter.dart';
import '../utils/typography.dart';
import 'schematic_canvas.dart';

/// Data entry describing a single tool inside the add-part palette sheet.
class ToolPaletteItem {
  const ToolPaletteItem({
    required this.tool,
    required this.label,
    this.subtitle,
    this.icon,
    this.dependentGlyph,
  });

  final EditorTool tool;
  final String label;
  final String? subtitle;
  final IconData? icon;
  final DependentGlyphSpec? dependentGlyph;
}

/// Data category rendered inside the add-part palette sheet/dialog.
///
/// Adding a future category (e.g. "مدار ۲" with capacitor, inductor, op-amp)
/// is a single new entry in [kToolPaletteCategories].
class ToolPaletteCategory {
  const ToolPaletteCategory({required this.title, required this.items});

  final String title;
  final List<ToolPaletteItem> items;
}

/// Glyph specification for a dependent source in the tool palette.
class DependentGlyphSpec {
  const DependentGlyphSpec({
    required this.isVoltageOutput,
    required this.controlLetter,
  });

  final bool isVoltageOutput;
  final String controlLetter;
}

const List<ToolPaletteCategory> kToolPaletteCategories = [
  ToolPaletteCategory(
    title: 'منابع و مقاومت',
    items: [
      ToolPaletteItem(
        tool: EditorTool.resistor,
        label: 'مقاومت (R)',
        icon: Icons.waves_rounded,
      ),
      ToolPaletteItem(
        tool: EditorTool.capacitor,
        label: 'خازن (C)',
        icon: Icons.electrical_services_rounded,
      ),
      ToolPaletteItem(
        tool: EditorTool.inductor,
        label: 'سلف (L)',
        icon: Icons.waves_rounded,
      ),
      ToolPaletteItem(
        tool: EditorTool.voltageSource,
        label: 'منبع ولتاژ (V)',
        icon: Icons.battery_charging_full_rounded,
      ),
      ToolPaletteItem(
        tool: EditorTool.currentSource,
        label: 'منبع جریان (I)',
        icon: Icons.arrow_forward_rounded,
      ),
      ToolPaletteItem(
        tool: EditorTool.acVoltage,
        label: 'منبع ولتاژ سینوسی (AC)',
        icon: Icons.graphic_eq_rounded,
      ),
      ToolPaletteItem(
        tool: EditorTool.acCurrent,
        label: 'منبع جریان سینوسی (AC)',
        icon: Icons.graphic_eq_rounded,
      ),
      ToolPaletteItem(
        tool: EditorTool.ground,
        label: 'زمین (GND)',
        icon: Icons.power_input_rounded,
      ),
    ],
  ),
  ToolPaletteCategory(
    title: 'منابع وابسته',
    items: [
      ToolPaletteItem(
        tool: EditorTool.vcvs,
        label: 'VCVS',
        subtitle: 'ولتاژ به ولتاژ',
        dependentGlyph: DependentGlyphSpec(
          isVoltageOutput: true,
          controlLetter: 'V',
        ),
      ),
      ToolPaletteItem(
        tool: EditorTool.vccs,
        label: 'VCCS',
        subtitle: 'جریان به ولتاژ',
        dependentGlyph: DependentGlyphSpec(
          isVoltageOutput: false,
          controlLetter: 'V',
        ),
      ),
      ToolPaletteItem(
        tool: EditorTool.ccvs,
        label: 'CCVS',
        subtitle: 'ولتاژ به جریان',
        dependentGlyph: DependentGlyphSpec(
          isVoltageOutput: true,
          controlLetter: 'I',
        ),
      ),
      ToolPaletteItem(
        tool: EditorTool.cccs,
        label: 'CCCS',
        subtitle: 'جریان به جریان',
        dependentGlyph: DependentGlyphSpec(
          isVoltageOutput: false,
          controlLetter: 'I',
        ),
      ),
    ],
  ),
  ToolPaletteCategory(
    title: 'عناصر فعال',
    items: [
      ToolPaletteItem(
        tool: EditorTool.opamp,
        label: 'آپ‌امپ ایده‌آل (OPAMP)',
        icon: Icons.change_history_rounded,
      ),
    ],
  ),
  ToolPaletteCategory(
    title: 'ابزارها',
    items: [
      ToolPaletteItem(
        tool: EditorTool.delete,
        label: 'پاک‌کن',
        subtitle: 'حذف المان یا سیم',
        icon: Icons.delete_outline_rounded,
      ),
    ],
  ),
];

/// Returns true when [tool] lives inside the `+` palette sheet/dialog.
bool isPaletteOnlyTool(EditorTool tool) {
  switch (tool) {
    case EditorTool.ground:
    case EditorTool.capacitor:
    case EditorTool.inductor:
    case EditorTool.acVoltage:
    case EditorTool.acCurrent:
    case EditorTool.vcvs:
    case EditorTool.vccs:
    case EditorTool.ccvs:
    case EditorTool.cccs:
    case EditorTool.opamp:
    case EditorTool.delete:
      return true;
    case EditorTool.select:
    case EditorTool.wire:
    case EditorTool.resistor:
    case EditorTool.voltageSource:
    case EditorTool.currentSource:
      return false;
  }
}

/// Returns the short one-line Persian hint for [tool], or empty for `select`.
String editorToolHint(EditorTool tool) {
  switch (tool) {
    case EditorTool.select:
      return '';
    case EditorTool.wire:
      return 'برای رسم سیم عمودبرهم، روی دو نقطه شبکه بزنید.';
    case EditorTool.delete:
      return 'برای حذف المان یا سیم، روی آن بزنید.';
    case EditorTool.ground:
      return 'برای قرار دادن گره زمین (GND)، روی یک نقطه شبکه بزنید.';
    case EditorTool.opamp:
      return 'برای قرار دادن آپ‌امپ ایده‌آل، روی یک نقطه شبکه بزنید.';
    case EditorTool.resistor:
    case EditorTool.capacitor:
    case EditorTool.inductor:
    case EditorTool.voltageSource:
    case EditorTool.currentSource:
    case EditorTool.acVoltage:
    case EditorTool.acCurrent:
    case EditorTool.vcvs:
    case EditorTool.vccs:
    case EditorTool.ccvs:
    case EditorTool.cccs:
      return 'روی پین اول (+) و سپس پین دوم (−) در شبکه بزنید.';
  }
}

/// Floating capsule tool dock (`انتخاب | سیم | مولتی‌متر | R | V | I | +`).
///
/// Renders horizontally at the bottom on narrow viewports and vertically at
/// the side on wide viewports. Every button is strictly 48x48 dp.
class EditorToolbar extends StatelessWidget {
  const EditorToolbar({
    super.key,
    required this.activeTool,
    required this.onToolSelected,
    this.direction = Axis.horizontal,
    this.useDialogForPalette = false,
    this.multimeterActive = false,
    this.multimeterEnabled = true,
    this.onMultimeterTap,
  });

  final EditorTool activeTool;
  final ValueChanged<EditorTool> onToolSelected;
  final Axis direction;
  final bool useDialogForPalette;
  final bool multimeterActive;
  final bool multimeterEnabled;
  final VoidCallback? onMultimeterTap;

  Future<void> _openPalette(BuildContext context) async {
    final chosen = await showToolPalette(
      context,
      activeTool: activeTool,
      asDialog: useDialogForPalette,
    );
    if (chosen != null) {
      onToolSelected(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isHorizontal = direction == Axis.horizontal;
    final moreActive = !multimeterActive && isPaletteOnlyTool(activeTool);

    final buttons = <Widget>[
      _DockButton(
        key: const Key('tool_select'),
        tooltip: 'انتخاب',
        selected: !multimeterActive && activeTool == EditorTool.select,
        onPressed: () => onToolSelected(EditorTool.select),
        child: const Icon(Icons.near_me_outlined, size: 21),
      ),
      _DockButton(
        key: const Key('tool_wire'),
        tooltip: 'سیم',
        selected: !multimeterActive && activeTool == EditorTool.wire,
        onPressed: () => onToolSelected(EditorTool.wire),
        child: const Icon(Icons.timeline_rounded, size: 21),
      ),
      _DockButton(
        key: const Key('tool_meter'),
        tooltip: 'مولتی‌متر',
        selected: multimeterActive,
        dimmed: !multimeterEnabled && !multimeterActive,
        onPressed: () => onMultimeterTap?.call(),
        child: const Icon(Icons.electrical_services_rounded, size: 21),
      ),
      _DockButton(
        key: const Key('tool_resistor'),
        tooltip: partTypeLabel(PartType.r),
        selected: !multimeterActive && activeTool == EditorTool.resistor,
        onPressed: () => onToolSelected(EditorTool.resistor),
        child: Text(
          'R',
          style: engineeringTextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      _DockButton(
        key: const Key('tool_voltage'),
        tooltip: partTypeLabel(PartType.v),
        selected: !multimeterActive && activeTool == EditorTool.voltageSource,
        onPressed: () => onToolSelected(EditorTool.voltageSource),
        child: Text(
          'V',
          style: engineeringTextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      _DockButton(
        key: const Key('tool_current'),
        tooltip: partTypeLabel(PartType.i),
        selected: !multimeterActive && activeTool == EditorTool.currentSource,
        onPressed: () => onToolSelected(EditorTool.currentSource),
        child: Text(
          'I',
          style: engineeringTextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      _DockButton(
        key: const Key('tool_more'),
        tooltip: 'افزودن المان',
        selected: moreActive,
        isAccent: true,
        onPressed: () => _openPalette(context),
        child: const Icon(Icons.add_rounded, size: 24),
      ),
    ];

    final content = isHorizontal
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(mainAxisSize: MainAxisSize.min, children: buttons),
          )
        : Column(mainAxisSize: MainAxisSize.min, children: buttons);

    return Container(
      margin: const EdgeInsets.all(6),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(AppRadius.capsule),
        border: Border.all(color: tokens.outline, width: 1),
        boxShadow: tokens.capsuleShadow,
      ),
      child: content,
    );
  }
}

/// Non-blocking one-line hint pill shown near the dock when a tool other than
/// `انتخاب` is active.
class EditorHintPill extends StatelessWidget {
  const EditorHintPill({super.key, required this.activeTool});

  final EditorTool activeTool;

  @override
  Widget build(BuildContext context) {
    final hint = editorToolHint(activeTool);
    if (hint.isEmpty) return const SizedBox.shrink();

    final tokens = AppTokens.of(context);
    return IgnorePointer(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(AppRadius.capsule),
          border: Border.all(color: tokens.outline, width: 1),
          boxShadow: tokens.capsuleShadow,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.info_outline_rounded, size: 15, color: tokens.primary),
            const SizedBox(width: AppSpacing.xs + 2),
            Flexible(
              child: Text(
                hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    super.key,
    required this.tooltip,
    required this.selected,
    required this.onPressed,
    required this.child,
    this.isAccent = false,
    this.dimmed = false,
  });

  final String tooltip;
  final bool selected;
  final bool isAccent;
  final bool dimmed;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final bg = isAccent
        ? tokens.accent
        : selected
        ? tokens.emphasis
        : Colors.transparent;
    final fg = isAccent
        ? tokens.onAccent
        : selected
        ? tokens.onEmphasis
        : dimmed
        ? tokens.inkMuted.withValues(alpha: 0.45)
        : tokens.ink;

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: selected,
        label: tooltip,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Material(
            color: bg,
            shape: CircleBorder(
              side: isAccent && selected
                  ? BorderSide(color: tokens.emphasis, width: 2.5)
                  : BorderSide.none,
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Center(
                child: IconTheme(
                  data: IconThemeData(color: fg, size: 21),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: fg),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the categorized add-part palette as a bottom sheet (narrow) or
/// dialog (wide).
Future<EditorTool?> showToolPalette(
  BuildContext context, {
  required EditorTool activeTool,
  bool asDialog = false,
}) {
  final content = _ToolPaletteContent(
    activeTool: activeTool,
    isDialog: asDialog,
  );

  if (asDialog) {
    return showDialog<EditorTool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sheet),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: content,
          ),
        ),
      ),
    );
  }

  return showModalBottomSheet<EditorTool>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
    ),
    builder: (sheetContext) =>
        Directionality(textDirection: TextDirection.rtl, child: content),
  );
}

class _ToolPaletteContent extends StatelessWidget {
  const _ToolPaletteContent({required this.activeTool, required this.isDialog});

  final EditorTool activeTool;
  final bool isDialog;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        isDialog ? AppSpacing.lg : 0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'افزودن المان و ابزارها',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'بستن',
                style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final category in kToolPaletteCategories) ...[
            Padding(
              padding: const EdgeInsets.only(
                top: AppSpacing.md,
                bottom: AppSpacing.sm,
              ),
              child: Text(
                category.title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkMuted,
                ),
              ),
            ),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final item in category.items)
                  _PaletteTile(
                    item: item,
                    selected: item.tool == activeTool,
                    onTap: () => Navigator.of(context).pop(item.tool),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final ToolPaletteItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDelete = item.tool == EditorTool.delete;
    final borderColor = selected
        ? tokens.primary
        : isDelete
        ? tokens.error.withValues(alpha: 0.45)
        : tokens.outline;
    final bgColor = selected
        ? tokens.primary.withValues(alpha: 0.12)
        : tokens.surfaceAlt.withValues(alpha: 0.55);
    final fgColor = selected
        ? tokens.primary
        : isDelete
        ? tokens.error
        : tokens.ink;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 120, minHeight: 52),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: borderColor, width: selected ? 1.5 : 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.dependentGlyph != null)
                SizedBox(
                  width: 34,
                  height: 26,
                  child: CustomPaint(
                    painter: _DependentSourceGlyphPainter(
                      spec: item.dependentGlyph!,
                      color: fgColor,
                      surfaceColor: tokens.surface,
                    ),
                  ),
                )
              else
                Icon(item.icon, size: 22, color: fgColor),
              const SizedBox(width: AppSpacing.sm),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: fgColor,
                    ),
                  ),
                  if (item.subtitle != null)
                    Text(
                      item.subtitle!,
                      style: TextStyle(fontSize: 10.5, color: tokens.inkMuted),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Distinct diamond glyph for VCVS / VCCS / CCVS / CCCS showing output type
/// (`+/−` vs. arrow) and control letter (`V` or `I`).
class _DependentSourceGlyphPainter extends CustomPainter {
  _DependentSourceGlyphPainter({
    required this.spec,
    required this.color,
    required this.surfaceColor,
  });

  final DependentGlyphSpec spec;
  final Color color;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const diamondCx = 12.0;
    const rx = 10.5;
    const ry = 10.5;

    final path = Path()
      ..moveTo(diamondCx, cy - ry)
      ..lineTo(diamondCx + rx, cy)
      ..lineTo(diamondCx, cy + ry)
      ..lineTo(diamondCx - rx, cy)
      ..close();

    canvas.drawPath(path, Paint()..color = surfaceColor);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    final innerPaint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    if (spec.isVoltageOutput) {
      // + on top, − on bottom inside diamond.
      const s = 2.6;
      const topY = -4.0;
      const botY = 4.2;
      canvas.drawLine(
        Offset(diamondCx - s, cy + topY),
        Offset(diamondCx + s, cy + topY),
        innerPaint,
      );
      canvas.drawLine(
        Offset(diamondCx, cy + topY - s),
        Offset(diamondCx, cy + topY + s),
        innerPaint,
      );
      canvas.drawLine(
        Offset(diamondCx - s, cy + botY),
        Offset(diamondCx + s, cy + botY),
        innerPaint,
      );
    } else {
      // Vertical arrow inside diamond pointing up.
      canvas.drawLine(
        Offset(diamondCx, cy + 5.2),
        Offset(diamondCx, cy - 5.2),
        innerPaint,
      );
      canvas.drawLine(
        Offset(diamondCx - 3.2, cy - 2.0),
        Offset(diamondCx, cy - 5.2),
        innerPaint,
      );
      canvas.drawLine(
        Offset(diamondCx + 3.2, cy - 2.0),
        Offset(diamondCx, cy - 5.2),
        innerPaint,
      );
    }

    // Control variable letter (V or I) beside the diamond.
    final tp = TextPainter(
      text: TextSpan(
        text: spec.controlLetter,
        style: engineeringTextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(24.5, cy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _DependentSourceGlyphPainter oldDelegate) {
    return oldDelegate.spec.isVoltageOutput != spec.isVoltageOutput ||
        oldDelegate.spec.controlLetter != spec.controlLetter ||
        oldDelegate.color != color ||
        oldDelegate.surfaceColor != surfaceColor;
  }
}
