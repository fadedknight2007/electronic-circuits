import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Singleton controller for the non-blocking top-center app toast rendered on
/// the root [Overlay] so it floats cleanly above sheets and dialogs without
/// blocking touches around it.
class AppToast {
  const AppToast._();

  static OverlayEntry? _activeEntry;
  static Timer? _dismissTimer;

  /// Shows a non-blocking toast under the top bar (at [topOffset] px).
  /// Replaces any currently visible toast and cancels its prior timer.
  static void show(
    BuildContext context,
    String message, {
    bool isError = false,
    Duration duration = const Duration(seconds: 3),
    double? topOffset,
  }) {
    dismiss();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final mq = MediaQuery.of(context);
    final effectiveTop = topOffset ?? (mq.padding.top + kToolbarHeight + 8.0);
    final maxWidth = math.min(360.0, mq.size.width - 32.0);

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) => _ToastOverlayWidget(
        message: message,
        isError: isError,
        topOffset: effectiveTop,
        maxWidth: maxWidth,
      ),
    );
    _activeEntry = entry;
    overlay.insert(entry);

    _dismissTimer = Timer(duration, () {
      if (identical(_activeEntry, entry)) {
        dismiss();
      }
    });
  }

  /// Immediately removes any active toast and cancels its timer.
  static void dismiss() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    final entry = _activeEntry;
    _activeEntry = null;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }
}

class _ToastOverlayWidget extends StatelessWidget {
  const _ToastOverlayWidget({
    required this.message,
    required this.isError,
    required this.topOffset,
    required this.maxWidth,
  });

  final String message;
  final bool isError;
  final double topOffset;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final bg = isError ? tokens.error : tokens.emphasis;
    final fg = isError ? tokens.surface : tokens.onEmphasis;

    return Positioned(
      top: topOffset,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: Semantics(
            liveRegion: true,
            label: message,
            child: Material(
              color: Colors.transparent,
              child: Container(
                key: const Key('app_toast'),
                constraints: BoxConstraints(maxWidth: maxWidth),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm + 2,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(AppRadius.capsule),
                  boxShadow: tokens.capsuleShadow,
                ),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: fg,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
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
