import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Three discrete snap states for the narrow-layout [ResultsSheet].
enum ResultsSheetSnap { collapsed, half, full }

/// Custom three-snap bottom sheet rendered over the schematic canvas on narrow
/// viewports (< 900 px). Preserves panel scroll and expansion state via an
/// [IndexedStack] with isolated [PrimaryScrollController.none] wrappers.
class ResultsSheet extends StatefulWidget {
  const ResultsSheet({
    super.key,
    required this.bodyHeight,
    required this.bottomSafeArea,
    required this.snap,
    required this.onSnapChanged,
    required this.resultsChild,
    required this.explanationChild,
    this.askChild,
    this.initialTabIndex = 0,
  });

  final double bodyHeight;
  final double bottomSafeArea;
  final ResultsSheetSnap snap;
  final ValueChanged<ResultsSheetSnap> onSnapChanged;
  final Widget resultsChild;
  final Widget explanationChild;
  final Widget? askChild;
  final int initialTabIndex;

  static const double headerHeight = 72.0;

  static double heightForSnap(
    ResultsSheetSnap snap, {
    required double bodyHeight,
    required double bottomSafeArea,
  }) {
    final collapsed = headerHeight + bottomSafeArea;
    final half = math.max(collapsed, bodyHeight * 0.5);
    final full = math.max(half, bodyHeight);
    return switch (snap) {
      ResultsSheetSnap.collapsed => collapsed,
      ResultsSheetSnap.half => half,
      ResultsSheetSnap.full => full,
    };
  }

  @override
  State<ResultsSheet> createState() => _ResultsSheetState();
}

class _ResultsSheetState extends State<ResultsSheet> {
  late int _tabIndex;
  double? _dragHeight;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTabIndex;
  }

  double _heightFor(ResultsSheetSnap snap) => ResultsSheet.heightForSnap(
    snap,
    bodyHeight: widget.bodyHeight,
    bottomSafeArea: widget.bottomSafeArea,
  );

  void _cycleSnap() {
    final next = switch (widget.snap) {
      ResultsSheetSnap.collapsed => ResultsSheetSnap.half,
      ResultsSheetSnap.half => ResultsSheetSnap.full,
      ResultsSheetSnap.full => ResultsSheetSnap.collapsed,
    };
    widget.onSnapChanged(next);
  }

  void _selectTab(int index) {
    setState(() => _tabIndex = index);
    if (widget.snap == ResultsSheetSnap.collapsed) {
      widget.onSnapChanged(ResultsSheetSnap.half);
    }
  }

  void _onHeaderDragStart(DragStartDetails details) {
    setState(() {
      _dragHeight = _heightFor(widget.snap);
    });
  }

  void _onHeaderDragUpdate(DragUpdateDetails details) {
    final minH = _heightFor(ResultsSheetSnap.collapsed);
    final maxH = _heightFor(ResultsSheetSnap.full);
    final base = _dragHeight ?? _heightFor(widget.snap);
    setState(() {
      _dragHeight = (base - details.delta.dy).clamp(minH, maxH).toDouble();
    });
  }

  void _onHeaderDragEnd(DragEndDetails details) {
    final current = _dragHeight ?? _heightFor(widget.snap);
    final velocity = details.primaryVelocity ?? 0.0;
    final collapsed = _heightFor(ResultsSheetSnap.collapsed);
    final half = _heightFor(ResultsSheetSnap.half);
    final full = _heightFor(ResultsSheetSnap.full);

    ResultsSheetSnap target;
    if (velocity < -500) {
      target = current < half ? ResultsSheetSnap.half : ResultsSheetSnap.full;
    } else if (velocity > 500) {
      target = current > half
          ? ResultsSheetSnap.half
          : ResultsSheetSnap.collapsed;
    } else {
      final dCollapsed = (current - collapsed).abs();
      final dHalf = (current - half).abs();
      final dFull = (current - full).abs();
      if (dCollapsed <= dHalf && dCollapsed <= dFull) {
        target = ResultsSheetSnap.collapsed;
      } else if (dHalf <= dFull) {
        target = ResultsSheetSnap.half;
      } else {
        target = ResultsSheetSnap.full;
      }
    }

    setState(() => _dragHeight = null);
    widget.onSnapChanged(target);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDragging = _dragHeight != null;
    final targetHeight = _dragHeight ?? _heightFor(widget.snap);
    final collapsedHeight = _heightFor(ResultsSheetSnap.collapsed);
    final contentHeight = math.max(0.0, targetHeight - collapsedHeight);
    final isCollapsed =
        widget.snap == ResultsSheetSnap.collapsed && !isDragging;
    // Give the inner IndexedStack a stable non-zero height when collapsed so
    // panels (including non-scrollable ErrorBanner fallbacks) never overflow
    // during collapse clipping, while keeping scroll/expansion state intact.
    final layoutContentHeight = math.max(
      contentHeight,
      math.max(120.0, _heightFor(ResultsSheetSnap.half) - collapsedHeight),
    );

    final hasAsk = widget.askChild != null;
    final safeIndex = hasAsk ? _tabIndex : math.min(_tabIndex, 1);

    return AnimatedContainer(
      duration: isDragging ? Duration.zero : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: targetHeight,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
        boxShadow: tokens.capsuleShadow,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
        border: Border(
          top: BorderSide(color: tokens.outline, width: 1),
          left: BorderSide(color: tokens.outline, width: 1),
          right: BorderSide(color: tokens.outline, width: 1),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: _onHeaderDragStart,
            onVerticalDragUpdate: _onHeaderDragUpdate,
            onVerticalDragEnd: _onHeaderDragEnd,
            child: Container(
              height: ResultsSheet.headerHeight,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: tokens.outline, width: 1),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Semantics(
                    button: true,
                    label: 'تغییر اندازه برگه نتایج',
                    child: InkWell(
                      key: const Key('results_sheet_handle'),
                      onTap: _cycleSnap,
                      borderRadius: BorderRadius.circular(AppRadius.capsule),
                      child: SizedBox(
                        width: double.infinity,
                        height: 23,
                        child: Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            decoration: BoxDecoration(
                              color: tokens.outlineStrong.withValues(
                                alpha: 0.6,
                              ),
                              borderRadius: BorderRadius.circular(
                                AppRadius.capsule,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: tokens.surfaceAlt,
                          borderRadius: BorderRadius.circular(
                            AppRadius.capsule,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _SheetTabButton(
                                label: 'نتایج',
                                selected: safeIndex == 0,
                                onTap: () => _selectTab(0),
                              ),
                            ),
                            Expanded(
                              child: _SheetTabButton(
                                label: 'گام‌به‌گام',
                                selected: safeIndex == 1,
                                onTap: () => _selectTab(1),
                              ),
                            ),
                            if (hasAsk)
                              Expanded(
                                child: _SheetTabButton(
                                  label: 'پرسش و What-If',
                                  selected: safeIndex == 2,
                                  onTap: () => _selectTab(2),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: IgnorePointer(
              ignoring: isCollapsed,
              child: ExcludeSemantics(
                excluding: isCollapsed,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: layoutContentHeight,
                    maxHeight: layoutContentHeight,
                    child: IndexedStack(
                      index: safeIndex,
                      children: [
                        PrimaryScrollController.none(
                          child: widget.resultsChild,
                        ),
                        PrimaryScrollController.none(
                          child: widget.explanationChild,
                        ),
                        if (hasAsk)
                          PrimaryScrollController.none(child: widget.askChild!),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.bottomSafeArea > 0)
            SizedBox(height: widget.bottomSafeArea),
        ],
      ),
    );
  }
}

class _SheetTabButton extends StatelessWidget {
  const _SheetTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Material(
      color: selected ? tokens.emphasis : Colors.transparent,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 42),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs + 2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? tokens.onEmphasis : tokens.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
