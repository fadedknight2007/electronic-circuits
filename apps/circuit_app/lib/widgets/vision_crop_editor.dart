import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../services/vision_line_extractor.dart';
import '../utils/typography.dart';

/// Interactive crop-box and 90° rotation preview widget.
///
/// Rotation is applied via [RotatedBox] BEFORE the crop rectangle is drawn,
/// matching the exact pipeline order in `packages/circuit_vision_native`
/// (EXIF align -> user 90° CW rotate -> user crop).
class VisionCropEditor extends StatefulWidget {
  const VisionCropEditor({
    super.key,
    required this.previewBytes,
    required this.previewWidth,
    required this.previewHeight,
    required this.quarterTurns,
    required this.cropRect,
    required this.onCropChanged,
  });

  final Uint8List previewBytes;
  final int previewWidth;
  final int previewHeight;
  final int quarterTurns;
  final VisionCropRect cropRect;
  final ValueChanged<VisionCropRect> onCropChanged;

  @override
  State<VisionCropEditor> createState() => _VisionCropEditorState();
}

enum _DragHandle {
  none,
  move,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
  left,
  right,
  top,
  bottom,
}

class _VisionCropEditorState extends State<VisionCropEditor> {
  static const double _minFraction = 0.08;
  static const double _handleHitRadius = 24.0;

  _DragHandle _activeHandle = _DragHandle.none;
  Offset? _lastPosition;

  double get _displayAspectRatio {
    final isOdd = widget.quarterTurns.isOdd;
    final w = isOdd ? widget.previewHeight : widget.previewWidth;
    final h = isOdd ? widget.previewWidth : widget.previewHeight;
    if (w <= 0 || h <= 0) return 1.0;
    return w / h;
  }

  _DragHandle _hitTestHandle(Offset local, Size size) {
    final r = Rect.fromLTRB(
      widget.cropRect.left * size.width,
      widget.cropRect.top * size.height,
      widget.cropRect.right * size.width,
      widget.cropRect.bottom * size.height,
    );

    bool near(Offset a, Offset b) => (a - b).distance <= _handleHitRadius;

    if (near(local, r.topLeft)) return _DragHandle.topLeft;
    if (near(local, r.topRight)) return _DragHandle.topRight;
    if (near(local, r.bottomLeft)) return _DragHandle.bottomLeft;
    if (near(local, r.bottomRight)) return _DragHandle.bottomRight;

    if ((local.dx - r.left).abs() <= _handleHitRadius * 0.8 &&
        local.dy >= r.top &&
        local.dy <= r.bottom) {
      return _DragHandle.left;
    }
    if ((local.dx - r.right).abs() <= _handleHitRadius * 0.8 &&
        local.dy >= r.top &&
        local.dy <= r.bottom) {
      return _DragHandle.right;
    }
    if ((local.dy - r.top).abs() <= _handleHitRadius * 0.8 &&
        local.dx >= r.left &&
        local.dx <= r.right) {
      return _DragHandle.top;
    }
    if ((local.dy - r.bottom).abs() <= _handleHitRadius * 0.8 &&
        local.dx >= r.left &&
        local.dx <= r.right) {
      return _DragHandle.bottom;
    }
    if (r.contains(local)) return _DragHandle.move;
    return _DragHandle.none;
  }

  void _applyDelta(Offset delta, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final dx = delta.dx / size.width;
    final dy = delta.dy / size.height;
    final c = widget.cropRect;

    var left = c.left;
    var top = c.top;
    var right = c.right;
    var bottom = c.bottom;

    switch (_activeHandle) {
      case _DragHandle.none:
        return;
      case _DragHandle.move:
        final clampedDx = dx.clamp(-left, 1.0 - right);
        final clampedDy = dy.clamp(-top, 1.0 - bottom);
        left += clampedDx;
        right += clampedDx;
        top += clampedDy;
        bottom += clampedDy;
      case _DragHandle.topLeft:
        left = (left + dx).clamp(0.0, right - _minFraction);
        top = (top + dy).clamp(0.0, bottom - _minFraction);
      case _DragHandle.topRight:
        right = (right + dx).clamp(left + _minFraction, 1.0);
        top = (top + dy).clamp(0.0, bottom - _minFraction);
      case _DragHandle.bottomLeft:
        left = (left + dx).clamp(0.0, right - _minFraction);
        bottom = (bottom + dy).clamp(top + _minFraction, 1.0);
      case _DragHandle.bottomRight:
        right = (right + dx).clamp(left + _minFraction, 1.0);
        bottom = (bottom + dy).clamp(top + _minFraction, 1.0);
      case _DragHandle.left:
        left = (left + dx).clamp(0.0, right - _minFraction);
      case _DragHandle.right:
        right = (right + dx).clamp(left + _minFraction, 1.0);
      case _DragHandle.top:
        top = (top + dy).clamp(0.0, bottom - _minFraction);
      case _DragHandle.bottom:
        bottom = (bottom + dy).clamp(top + _minFraction, 1.0);
    }

    widget.onCropChanged(
      VisionCropRect(left: left, top: top, right: right, bottom: bottom),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final rotatedW = widget.quarterTurns.isOdd
        ? widget.previewHeight
        : widget.previewWidth;
    final rotatedH = widget.quarterTurns.isOdd
        ? widget.previewWidth
        : widget.previewHeight;
    final cropW = (rotatedW * widget.cropRect.width).round();
    final cropH = (rotatedH * widget.cropRect.height).round();

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: AspectRatio(
                  aspectRatio: _displayAspectRatio,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final size = constraints.biggest;
                      return GestureDetector(
                        key: const Key('vision_crop_gesture_area'),
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (details) {
                          _activeHandle = _hitTestHandle(
                            details.localPosition,
                            size,
                          );
                          _lastPosition = details.localPosition;
                        },
                        onPanUpdate: (details) {
                          if (_lastPosition == null ||
                              _activeHandle == _DragHandle.none) {
                            return;
                          }
                          _applyDelta(
                            details.localPosition - _lastPosition!,
                            size,
                          );
                          _lastPosition = details.localPosition;
                        },
                        onPanEnd: (_) {
                          _activeHandle = _DragHandle.none;
                          _lastPosition = null;
                        },
                        onPanCancel: () {
                          _activeHandle = _DragHandle.none;
                          _lastPosition = null;
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            RotatedBox(
                              key: const Key('vision_crop_rotated_box'),
                              quarterTurns: widget.quarterTurns,
                              child: Image.memory(
                                widget.previewBytes,
                                fit: BoxFit.fill,
                                gaplessPlayback: true,
                                errorBuilder: (_, _, _) => ColoredBox(
                                  color: colorScheme.surfaceContainerHighest,
                                  child: const Center(
                                    child: Icon(
                                      Icons.broken_image_outlined,
                                      size: 40,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            CustomPaint(
                              painter: _CropOverlayPainter(
                                cropRect: widget.cropRect,
                                accentColor: colorScheme.primary,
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
          PositionedDirectional(
            bottom: 8,
            end: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    '${math.max(1, cropW)}×${math.max(1, cropH)} px  •  ${widget.quarterTurns * 90}°',
                    style: engineeringTextStyle(
                      fontSize: 11,
                      color: Colors.white,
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

class _CropOverlayPainter extends CustomPainter {
  _CropOverlayPainter({required this.cropRect, required this.accentColor});

  final VisionCropRect cropRect;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final crop = Rect.fromLTRB(
      cropRect.left * size.width,
      cropRect.top * size.height,
      cropRect.right * size.width,
      cropRect.bottom * size.height,
    );

    // Dim everything outside the selected crop box.
    final scrimPath = Path()
      ..addRect(full)
      ..addRect(crop)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      scrimPath,
      Paint()..color = Colors.black.withValues(alpha: 0.52),
    );

    // Subtle rule-of-thirds guides inside crop box.
    final guidePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 0.8;
    for (var i = 1; i <= 2; i++) {
      final gx = crop.left + crop.width * i / 3.0;
      final gy = crop.top + crop.height * i / 3.0;
      canvas.drawLine(
        Offset(gx, crop.top),
        Offset(gx, crop.bottom),
        guidePaint,
      );
      canvas.drawLine(
        Offset(crop.left, gy),
        Offset(crop.right, gy),
        guidePaint,
      );
    }

    // Crisp crop border.
    canvas.drawRect(
      crop,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Corner L-handles.
    final handleLen = math.min(20.0, math.min(crop.width, crop.height) * 0.3);
    final cornerPaint = Paint()
      ..color = accentColor
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;

    void drawCorner(Offset origin, double dx, double dy) {
      canvas.drawLine(origin, origin + Offset(dx, 0), cornerPaint);
      canvas.drawLine(origin, origin + Offset(0, dy), cornerPaint);
    }

    drawCorner(crop.topLeft, handleLen, handleLen);
    drawCorner(crop.topRight, -handleLen, handleLen);
    drawCorner(crop.bottomLeft, handleLen, -handleLen);
    drawCorner(crop.bottomRight, -handleLen, -handleLen);
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect ||
        oldDelegate.accentColor != accentColor;
  }
}
