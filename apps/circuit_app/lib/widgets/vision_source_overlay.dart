import 'dart:math' as math;

import 'package:circuit_vision/circuit_vision.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../utils/typography.dart';

/// Displays the source image (or a blank canvas sized to `input.width x
/// input.height`) overlaid with detected segments, text boxes, junctions,
/// `sourceBoxes`, and any highlighted warning box.
class VisionSourceOverlay extends StatelessWidget {
  const VisionSourceOverlay({
    super.key,
    required this.input,
    required this.result,
    this.sourceImage,
    this.selectedPartId,
    this.highlightedBox,
    this.deletedPartIds = const {},
    this.unresolvedPolarityIds = const {},
    this.onBoxTap,
  });

  final VisionInput input;
  final VisionResult result;
  final ImageProvider? sourceImage;
  final String? selectedPartId;
  final PixelBox? highlightedBox;
  final Set<String> deletedPartIds;
  final Set<String> unresolvedPolarityIds;
  final ValueChanged<String>? onBoxTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final aspectRatio = input.width / input.height;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border.all(color: colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 0.75,
              maxScale: 5.0,
              boundaryMargin: const EdgeInsets.all(24),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: AspectRatio(
                    aspectRatio: aspectRatio,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final size = constraints.biggest;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (details) {
                            if (onBoxTap == null) return;
                            final scaleX = input.width / size.width;
                            final scaleY = input.height / size.height;
                            final px = details.localPosition.dx * scaleX;
                            final py = details.localPosition.dy * scaleY;
                            final hitId = _hitTestBox(px, py);
                            if (hitId != null) {
                              onBoxTap!(hitId);
                            }
                          },
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (sourceImage != null)
                                Image(
                                  image: sourceImage!,
                                  fit: BoxFit.fill,
                                  errorBuilder: (_, _, _) =>
                                      _BlankSourceBackdrop(
                                        colorScheme: colorScheme,
                                      ),
                                )
                              else
                                _BlankSourceBackdrop(colorScheme: colorScheme),
                              CustomPaint(
                                painter: _VisionOverlayPainter(
                                  input: input,
                                  sourceBoxes: result.sourceBoxes,
                                  selectedPartId: selectedPartId,
                                  highlightedBox: highlightedBox,
                                  deletedPartIds: deletedPartIds,
                                  unresolvedPolarityIds: unresolvedPolarityIds,
                                  colorScheme: colorScheme,
                                  tokens: tokens,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            bottom: 6,
            end: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.surface.withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    '${input.width.round()}×${input.height.round()} px',
                    style: engineeringTextStyle(
                      fontSize: 10.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String? _hitTestBox(double px, double py) {
    String? bestId;
    double bestArea = double.infinity;
    for (final entry in result.sourceBoxes.entries) {
      final b = entry.value;
      if (px >= b.left && px <= b.right && py >= b.top && py <= b.bottom) {
        if (b.area < bestArea) {
          bestArea = b.area;
          bestId = entry.key;
        }
      }
    }
    return bestId;
  }
}

class _BlankSourceBackdrop extends StatelessWidget {
  const _BlankSourceBackdrop({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: colorScheme.surface,
      child: Center(
        child: IgnorePointer(
          child: Text(
            'بدون تصویر مرجع',
            style: TextStyle(
              fontSize: 12,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
            ),
          ),
        ),
      ),
    );
  }
}

class _VisionOverlayPainter extends CustomPainter {
  _VisionOverlayPainter({
    required this.input,
    required this.sourceBoxes,
    required this.selectedPartId,
    required this.highlightedBox,
    required this.deletedPartIds,
    required this.unresolvedPolarityIds,
    required this.colorScheme,
    required this.tokens,
  });

  final VisionInput input;
  final Map<String, PixelBox> sourceBoxes;
  final String? selectedPartId;
  final PixelBox? highlightedBox;
  final Set<String> deletedPartIds;
  final Set<String> unresolvedPolarityIds;
  final ColorScheme colorScheme;
  final AppTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / input.width;
    final sy = size.height / input.height;

    Offset toLocal(PixelPoint p) => Offset(p.x * sx, p.y * sy);
    Rect toRect(PixelBox b) =>
        Rect.fromLTRB(b.left * sx, b.top * sy, b.right * sx, b.bottom * sy);

    // Subtle pixel frame grid.
    final framePaint = Paint()
      ..color = colorScheme.outlineVariant.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawRect(Offset.zero & size, framePaint);

    // Detected wire segments (faint reference layer).
    final segPaint = Paint()
      ..color = const Color(0xFF334155).withValues(alpha: 0.35)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (final seg in input.segments) {
      canvas.drawLine(toLocal(seg.p1), toLocal(seg.p2), segPaint);
    }

    // Detected text boxes.
    final textPaint = Paint()
      ..color = colorScheme.outline.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    for (final t in input.texts) {
      canvas.drawRect(toRect(t.box), textPaint);
    }

    // Detected junctions.
    final jPaint = Paint()..color = tokens.success.withValues(alpha: 0.7);
    for (final j in input.junctions) {
      canvas.drawCircle(toLocal(j.point), 3.0, jPaint);
    }

    // Component source boxes.
    for (final entry in sourceBoxes.entries) {
      final id = entry.key;
      final box = entry.value;
      final rect = toRect(box);
      final isSelected = id == selectedPartId;
      final isDeleted = deletedPartIds.contains(id);
      final isPolarityUnresolved = unresolvedPolarityIds.contains(id);

      final Color borderColor;
      final Color fillColor;
      if (isDeleted) {
        borderColor = colorScheme.outline.withValues(alpha: 0.45);
        fillColor = colorScheme.surfaceContainerHighest.withValues(alpha: 0.18);
      } else if (isSelected) {
        borderColor = colorScheme.primary;
        fillColor = colorScheme.primary.withValues(alpha: 0.16);
      } else if (isPolarityUnresolved) {
        borderColor = tokens.warning;
        fillColor = tokens.warningContainer.withValues(alpha: 0.25);
      } else {
        borderColor = tokens.success.withValues(alpha: 0.85);
        fillColor = tokens.success.withValues(alpha: 0.14);
      }

      canvas.drawRect(rect, Paint()..color = fillColor);
      canvas.drawRect(
        rect,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? 2.6 : 1.4,
      );

      final labelPainter = TextPainter(
        text: TextSpan(
          text: isDeleted ? '$id (حذف)' : id,
          style: engineeringTextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: isSelected
                ? colorScheme.onPrimary
                : isDeleted
                ? colorScheme.onSurfaceVariant
                : borderColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final tagLeft = math.max(0.0, rect.left);
      final tagTop = math.max(0.0, rect.top - labelPainter.height - 3);
      final tagRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          tagLeft,
          tagTop,
          labelPainter.width + 6,
          labelPainter.height + 2,
        ),
        const Radius.circular(3),
      );
      canvas.drawRRect(
        tagRect,
        Paint()
          ..color = isSelected
              ? colorScheme.primary
              : colorScheme.surface.withValues(alpha: 0.9),
      );
      labelPainter.paint(canvas, Offset(tagLeft + 3, tagTop + 1));
    }

    // Highlighted warning box (including point/line warning boxes).
    if (highlightedBox != null) {
      final raw = toRect(highlightedBox!);
      final inflated = Rect.fromLTRB(
        raw.width < 16 ? raw.center.dx - 10 : raw.left - 3,
        raw.height < 16 ? raw.center.dy - 10 : raw.top - 3,
        raw.width < 16 ? raw.center.dx + 10 : raw.right + 3,
        raw.height < 16 ? raw.center.dy + 10 : raw.bottom + 3,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(inflated, const Radius.circular(4)),
        Paint()..color = const Color(0xFFDC2626).withValues(alpha: 0.12),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(inflated, const Radius.circular(4)),
        Paint()
          ..color = const Color(0xFFDC2626)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VisionOverlayPainter oldDelegate) {
    return oldDelegate.input != input ||
        oldDelegate.sourceBoxes != sourceBoxes ||
        oldDelegate.selectedPartId != selectedPartId ||
        oldDelegate.highlightedBox != highlightedBox ||
        oldDelegate.deletedPartIds != deletedPartIds ||
        oldDelegate.unresolvedPolarityIds != unresolvedPolarityIds ||
        oldDelegate.colorScheme != colorScheme ||
        oldDelegate.tokens != tokens;
  }
}
