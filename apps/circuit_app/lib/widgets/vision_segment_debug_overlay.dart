import 'dart:typed_data';

import 'package:circuit_vision/circuit_vision.dart';
import 'package:material_ui/material_ui.dart';

import '../services/vision_line_extractor.dart';
import '../utils/typography.dart';

/// Preview layer shown inside [VisionSegmentDebugOverlay].
enum VisionPreviewMode { original, binary, morphology, finalLines }

/// Displays the cropped+rotated image or intermediate debug masks overlaid
/// with extracted V2b H/V segments.
///
/// Horizontal segments are drawn in teal (`#0D9488`) and vertical segments in
/// blue (`#2563EB`), with crisp endpoint dots for visual verification.
class VisionSegmentDebugOverlay extends StatelessWidget {
  const VisionSegmentDebugOverlay({
    super.key,
    required this.output,
    required this.showSegments,
    this.previewMode = VisionPreviewMode.finalLines,
  });

  final VisionLineOutput output;
  final bool showSegments;
  final VisionPreviewMode previewMode;

  Uint8List? get _activeBytes {
    switch (previewMode) {
      case VisionPreviewMode.original:
      case VisionPreviewMode.finalLines:
        return output.overlayImageBytes;
      case VisionPreviewMode.binary:
        return output.binaryMaskPng;
      case VisionPreviewMode.morphology:
        return output.morphMaskPng;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final aspectRatio = (output.width > 0 && output.height > 0)
        ? output.width / output.height
        : 1.0;
    final activeBytes = _activeBytes;
    final shouldPaintSegments =
        previewMode == VisionPreviewMode.finalLines && showSegments;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: activeBytes == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'تصویر دیباگ برای این لایه در دسترس نیست.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : InteractiveViewer(
                    minScale: 0.75,
                    maxScale: 6.0,
                    boundaryMargin: const EdgeInsets.all(24),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: AspectRatio(
                          aspectRatio: aspectRatio,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.memory(
                                activeBytes,
                                fit: BoxFit.fill,
                                errorBuilder: (_, _, _) => ColoredBox(
                                  color: colorScheme.surface,
                                  child: const Center(
                                    child: Icon(
                                      Icons.broken_image_outlined,
                                      size: 36,
                                    ),
                                  ),
                                ),
                              ),
                              if (shouldPaintSegments)
                                CustomPaint(
                                  key: const Key('vision_segment_overlay_paint'),
                                  painter: _SegmentOverlayPainter(
                                    imageWidth: output.width.toDouble(),
                                    imageHeight: output.height.toDouble(),
                                    segments: output.segments,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          PositionedDirectional(
            bottom: 8,
            end: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.surface.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.75),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    '${output.width}×${output.height} px  •  ${output.segments.length} seg',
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
}

class _SegmentOverlayPainter extends CustomPainter {
  _SegmentOverlayPainter({
    required this.imageWidth,
    required this.imageHeight,
    required this.segments,
  });

  final double imageWidth;
  final double imageHeight;
  final List<DetectedSegment> segments;

  static const Color _horizontalColor = Color(0xFF0D9488);
  static const Color _verticalColor = Color(0xFF2563EB);

  @override
  void paint(Canvas canvas, Size size) {
    if (imageWidth <= 0 || imageHeight <= 0) return;
    final sx = size.width / imageWidth;
    final sy = size.height / imageHeight;

    final hPaint = Paint()
      ..color = _horizontalColor.withValues(alpha: 0.9)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    final vPaint = Paint()
      ..color = _verticalColor.withValues(alpha: 0.9)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    final dotFill = Paint()..style = PaintingStyle.fill;

    for (final seg in segments) {
      final p1 = Offset(seg.p1.x * sx, seg.p1.y * sy);
      final p2 = Offset(seg.p2.x * sx, seg.p2.y * sy);
      final isHorizontal =
          (seg.p2.x - seg.p1.x).abs() >= (seg.p2.y - seg.p1.y).abs();
      final paint = isHorizontal ? hPaint : vPaint;
      canvas.drawLine(p1, p2, paint);
      dotFill.color = isHorizontal ? _horizontalColor : _verticalColor;
      canvas.drawCircle(p1, 3.0, dotFill);
      canvas.drawCircle(p2, 3.0, dotFill);
    }
  }

  @override
  bool shouldRepaint(covariant _SegmentOverlayPainter oldDelegate) {
    return oldDelegate.imageWidth != imageWidth ||
        oldDelegate.imageHeight != imageHeight ||
        oldDelegate.segments != segments;
  }
}
