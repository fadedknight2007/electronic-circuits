import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../services/vision_line_extractor.dart';
import '../utils/typography.dart';

/// Interactive crop-box, zoom/pan, and 90° rotation preview widget.
///
/// Rotation is applied via [RotatedBox] BEFORE the crop rectangle is mapped,
/// matching the exact pipeline order in `packages/circuit_vision_native`
/// (EXIF align -> user 90° CW rotate -> user crop).
///
/// All crop handles are hit-tested and painted in **screen space** so handle
/// size and `>= 48×48 dp` touch targets stay constant regardless of zoom level.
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
  panImage,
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

  /// Half-side of the square hit box for corners and edge midpoints (`48×48 dp`).
  static const double _handleHitHalf = 24.0;
  static const double _edgeBandHalf = 14.0;
  static const double _viewportPadding = 24.0;

  static const double _minScale = 1.0;
  static const double _maxScale = 4.0;
  static const double _zoomStep = 0.5;

  double _scale = 1.0;
  Offset _pan = Offset.zero;

  _DragHandle _activeHandle = _DragHandle.none;
  bool _isPinching = false;
  double _gestureStartScale = 1.0;
  Offset _gestureStartPan = Offset.zero;
  Offset _gestureStartFocal = Offset.zero;
  Offset? _lastFocalPoint;
  Size _lastViewportSize = Size.zero;

  @override
  void didUpdateWidget(covariant VisionCropEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.quarterTurns != widget.quarterTurns ||
        oldWidget.previewWidth != widget.previewWidth ||
        oldWidget.previewHeight != widget.previewHeight) {
      _scale = 1.0;
      _pan = Offset.zero;
      _activeHandle = _DragHandle.none;
      _isPinching = false;
    }
  }

  double get _displayAspectRatio {
    final isOdd = widget.quarterTurns.isOdd;
    final w = isOdd ? widget.previewHeight : widget.previewWidth;
    final h = isOdd ? widget.previewWidth : widget.previewHeight;
    if (w <= 0 || h <= 0) return 1.0;
    return w / h;
  }

  Rect _baseImageRect(Size viewport) {
    final availW = math.max(1.0, viewport.width - _viewportPadding * 2);
    final availH = math.max(1.0, viewport.height - _viewportPadding * 2);
    final ar = _displayAspectRatio;

    double w;
    double h;
    if (availW / availH > ar) {
      h = availH;
      w = h * ar;
    } else {
      w = availW;
      h = w / ar;
    }
    return Rect.fromCenter(
      center: Offset(viewport.width / 2, viewport.height / 2),
      width: w,
      height: h,
    );
  }

  Offset _clampPan(Offset rawPan, double scale, Size viewport) {
    if (scale <= 1.001) return Offset.zero;
    final base = _baseImageRect(viewport);
    final scaledW = base.width * scale;
    final scaledH = base.height * scale;
    // Allow panning corners comfortably to the center without losing the image.
    final maxPanX = math.max(0.0, (scaledW - math.min(base.width * 0.4, 80.0)) / 2);
    final maxPanY = math.max(0.0, (scaledH - math.min(base.height * 0.4, 80.0)) / 2);
    return Offset(
      rawPan.dx.clamp(-maxPanX, maxPanX).toDouble(),
      rawPan.dy.clamp(-maxPanY, maxPanY).toDouble(),
    );
  }

  Rect _imageRectInScreen(Size viewport) {
    final base = _baseImageRect(viewport);
    final clampedPan = _clampPan(_pan, _scale, viewport);
    return Rect.fromCenter(
      center: base.center + clampedPan,
      width: base.width * _scale,
      height: base.height * _scale,
    );
  }

  Rect _cropRectInScreen(Rect imgRect) {
    final c = widget.cropRect;
    return Rect.fromLTRB(
      imgRect.left + c.left * imgRect.width,
      imgRect.top + c.top * imgRect.height,
      imgRect.left + c.right * imgRect.width,
      imgRect.top + c.bottom * imgRect.height,
    );
  }

  bool _inSquareHit(Offset point, Offset target) {
    return (point.dx - target.dx).abs() <= _handleHitHalf &&
        (point.dy - target.dy).abs() <= _handleHitHalf;
  }

  _DragHandle _hitTestHandle(Offset local, Rect imgRect) {
    final r = _cropRectInScreen(imgRect);

    // 1. Check 4 corner 48×48 dp hit targets (pick closest if overlapping).
    final corners = <(_DragHandle, Offset)>[
      (_DragHandle.topLeft, r.topLeft),
      (_DragHandle.topRight, r.topRight),
      (_DragHandle.bottomLeft, r.bottomLeft),
      (_DragHandle.bottomRight, r.bottomRight),
    ];
    _DragHandle bestCorner = _DragHandle.none;
    double bestCornerDist = double.infinity;
    for (final (handle, pos) in corners) {
      if (_inSquareHit(local, pos)) {
        final d = (local - pos).distance;
        if (d < bestCornerDist) {
          bestCornerDist = d;
          bestCorner = handle;
        }
      }
    }
    if (bestCorner != _DragHandle.none) return bestCorner;

    // 2. Check 4 edge midpoint 48×48 dp hit targets (pick closest if overlapping).
    final midpoints = <(_DragHandle, Offset)>[
      (_DragHandle.top, Offset(r.center.dx, r.top)),
      (_DragHandle.bottom, Offset(r.center.dx, r.bottom)),
      (_DragHandle.left, Offset(r.left, r.center.dy)),
      (_DragHandle.right, Offset(r.right, r.center.dy)),
    ];
    _DragHandle bestMid = _DragHandle.none;
    double bestMidDist = double.infinity;
    for (final (handle, pos) in midpoints) {
      if (_inSquareHit(local, pos)) {
        final d = (local - pos).distance;
        if (d < bestMidDist) {
          bestMidDist = d;
          bestMid = handle;
        }
      }
    }
    if (bestMid != _DragHandle.none) return bestMid;

    // 3. Also allow grabbing anywhere along an edge band.
    if ((local.dx - r.left).abs() <= _edgeBandHalf &&
        local.dy >= r.top &&
        local.dy <= r.bottom) {
      return _DragHandle.left;
    }
    if ((local.dx - r.right).abs() <= _edgeBandHalf &&
        local.dy >= r.top &&
        local.dy <= r.bottom) {
      return _DragHandle.right;
    }
    if ((local.dy - r.top).abs() <= _edgeBandHalf &&
        local.dx >= r.left &&
        local.dx <= r.right) {
      return _DragHandle.top;
    }
    if ((local.dy - r.bottom).abs() <= _edgeBandHalf &&
        local.dx >= r.left &&
        local.dx <= r.right) {
      return _DragHandle.bottom;
    }

    // 4. Inside crop box drags/moves the box; outside pans the photo when zoomed.
    if (r.contains(local)) return _DragHandle.move;
    return _scale > 1.001 ? _DragHandle.panImage : _DragHandle.none;
  }

  void _applyCropDelta(Offset deltaPx, Rect imgRect) {
    if (imgRect.width <= 0 || imgRect.height <= 0) return;
    final dx = deltaPx.dx / imgRect.width;
    final dy = deltaPx.dy / imgRect.height;
    final c = widget.cropRect;

    var left = c.left;
    var top = c.top;
    var right = c.right;
    var bottom = c.bottom;

    switch (_activeHandle) {
      case _DragHandle.none:
      case _DragHandle.panImage:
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
      VisionCropRect(
        left: left.clamp(0.0, 1.0).toDouble(),
        top: top.clamp(0.0, 1.0).toDouble(),
        right: right.clamp(0.0, 1.0).toDouble(),
        bottom: bottom.clamp(0.0, 1.0).toDouble(),
      ),
    );
  }

  void _setZoom(double targetScale, {Offset? focalPoint}) {
    final nextScale = targetScale.clamp(_minScale, _maxScale).toDouble();
    final viewport = _lastViewportSize;
    if (viewport.isEmpty) {
      setState(() {
        _scale = nextScale;
        if (nextScale <= 1.001) _pan = Offset.zero;
      });
      return;
    }

    final base = _baseImageRect(viewport);
    final anchor = focalPoint ?? base.center;
    final worldOffset = (anchor - (base.center + _pan)) / _scale;
    final nextPan = _clampPan(
      anchor - base.center - worldOffset * nextScale,
      nextScale,
      viewport,
    );

    setState(() {
      _scale = nextScale;
      _pan = nextPan;
    });
  }

  void _resetView() {
    setState(() {
      _scale = 1.0;
      _pan = Offset.zero;
    });
  }

  void _handleScaleStart(ScaleStartDetails details, Size viewport) {
    _lastFocalPoint = details.localFocalPoint;
    if (details.pointerCount >= 2) {
      _isPinching = true;
      _activeHandle = _DragHandle.none;
      _gestureStartScale = _scale;
      _gestureStartPan = _pan;
      _gestureStartFocal = details.localFocalPoint;
      return;
    }

    _isPinching = false;
    final imgRect = _imageRectInScreen(viewport);
    _activeHandle = _hitTestHandle(details.localFocalPoint, imgRect);
    _gestureStartScale = _scale;
    _gestureStartPan = _pan;
    _gestureStartFocal = details.localFocalPoint;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details, Size viewport) {
    if (details.pointerCount >= 2) {
      if (!_isPinching) {
        _isPinching = true;
        _activeHandle = _DragHandle.none;
        _gestureStartScale = _scale;
        _gestureStartPan = _pan;
        _gestureStartFocal = details.localFocalPoint;
      }
      final base = _baseImageRect(viewport);
      final nextScale = (_gestureStartScale * details.scale)
          .clamp(_minScale, _maxScale)
          .toDouble();
      final worldOffset =
          (_gestureStartFocal - (base.center + _gestureStartPan)) /
          _gestureStartScale;
      final nextPan = _clampPan(
        details.localFocalPoint - base.center - worldOffset * nextScale,
        nextScale,
        viewport,
      );
      setState(() {
        _scale = nextScale;
        _pan = nextPan;
      });
      _lastFocalPoint = details.localFocalPoint;
      return;
    }

    if (_isPinching) {
      // Transitioned from 2 pointers back to 1; stop until next gesture.
      _lastFocalPoint = details.localFocalPoint;
      return;
    }

    final last = _lastFocalPoint;
    if (last == null) {
      _lastFocalPoint = details.localFocalPoint;
      return;
    }
    final delta = details.localFocalPoint - last;
    _lastFocalPoint = details.localFocalPoint;

    if (_activeHandle == _DragHandle.panImage) {
      setState(() {
        _pan = _clampPan(_pan + delta, _scale, viewport);
      });
      return;
    }

    if (_activeHandle != _DragHandle.none) {
      final imgRect = _imageRectInScreen(viewport);
      _applyCropDelta(delta, imgRect);
    }
  }

  void _handleScaleEnd(ScaleEndDetails _) {
    _isPinching = false;
    _activeHandle = _DragHandle.none;
    _lastFocalPoint = null;
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final deltaScale = event.scrollDelta.dy < 0 ? 0.25 : -0.25;
      _setZoom(_scale + deltaScale, focalPoint: event.localPosition);
    }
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

    final isZoomed = _scale > 1.001;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final viewport = constraints.biggest;
                _lastViewportSize = viewport;
                final imgRect = _imageRectInScreen(viewport);
                final cropScreen = _cropRectInScreen(imgRect);

                return Listener(
                  onPointerSignal: _handlePointerSignal,
                  child: GestureDetector(
                    key: const Key('vision_crop_gesture_area'),
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: (d) => _handleScaleStart(d, viewport),
                    onScaleUpdate: (d) => _handleScaleUpdate(d, viewport),
                    onScaleEnd: _handleScaleEnd,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned(
                          left: imgRect.left,
                          top: imgRect.top,
                          width: imgRect.width,
                          height: imgRect.height,
                          child: RotatedBox(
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
                        ),
                        // Screen-space crop overlay & constant-size handles.
                        IgnorePointer(
                          child: CustomPaint(
                            key: const Key('vision_crop_overlay_paint'),
                            painter: _CropOverlayPainter(
                              cropRect: cropScreen,
                              accentColor: colorScheme.primary,
                            ),
                          ),
                        ),
                        PositionedDirectional(
                          bottom: 8,
                          end: 8,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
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
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              key: const Key('vision_crop_zoom_out_button'),
              tooltip: 'کوچک‌نمایی',
              visualDensity: VisualDensity.compact,
              onPressed: _scale > _minScale + 0.001
                  ? () => _setZoom(_scale - _zoomStep)
                  : null,
              icon: const Icon(Icons.remove_rounded, size: 18),
              style: IconButton.styleFrom(
                minimumSize: const Size(36, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  '${_scale.toStringAsFixed(1)}×',
                  key: const Key('vision_crop_zoom_label'),
                  style: engineeringTextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            IconButton(
              key: const Key('vision_crop_zoom_in_button'),
              tooltip: 'بزرگ‌نمایی',
              visualDensity: VisualDensity.compact,
              onPressed: _scale < _maxScale - 0.001
                  ? () => _setZoom(_scale + _zoomStep)
                  : null,
              icon: const Icon(Icons.add_rounded, size: 18),
              style: IconButton.styleFrom(
                minimumSize: const Size(36, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 6),
            TextButton.icon(
              key: const Key('vision_crop_reset_view_button'),
              onPressed: isZoomed || _pan != Offset.zero ? _resetView : null,
              icon: const Icon(Icons.fit_screen_rounded, size: 16),
              label: const Text('بازنشانی نما', style: TextStyle(fontSize: 12)),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  _CropOverlayPainter({required this.cropRect, required this.accentColor});

  /// Screen-space crop rectangle (constant handle sizes at every zoom level).
  final Rect cropRect;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final crop = cropRect;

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

    // Crisp dual-tone crop border (dark outer edge + white inner line).
    canvas.drawRect(
      crop,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );
    canvas.drawRect(
      crop,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // High-contrast L-shaped corner brackets in screen space (constant size).
    final cornerLen = math
        .min(26.0, math.min(crop.width, crop.height) * 0.35)
        .clamp(10.0, 26.0);
    final outlinePaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.82)
      ..strokeWidth = 7.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final fillPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final accentPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.85)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    void drawCorner(Offset origin, double dx, double dy) {
      final path = Path()
        ..moveTo(origin.dx + dx, origin.dy)
        ..lineTo(origin.dx, origin.dy)
        ..lineTo(origin.dx, origin.dy + dy);
      canvas.drawPath(path, outlinePaint);
      canvas.drawPath(path, fillPaint);
      canvas.drawPath(path, accentPaint);
    }

    drawCorner(crop.topLeft, cornerLen, cornerLen);
    drawCorner(crop.topRight, -cornerLen, cornerLen);
    drawCorner(crop.bottomLeft, cornerLen, -cornerLen);
    drawCorner(crop.bottomRight, -cornerLen, -cornerLen);

    // Short centered edge bars (white pill with dark outline).
    final edgeLen = math
        .min(28.0, math.min(crop.width, crop.height) * 0.32)
        .clamp(12.0, 28.0);
    final barOutline = Paint()
      ..color = Colors.black.withValues(alpha: 0.82)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final barFill = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    void drawEdgeBar(Rect bar) {
      final rr = RRect.fromRectAndRadius(bar, const Radius.circular(3));
      canvas.drawRRect(rr, barFill);
      canvas.drawRRect(rr, barOutline);
    }

    const thickness = 5.0;
    // Top & bottom horizontal bars.
    drawEdgeBar(
      Rect.fromCenter(
        center: Offset(crop.center.dx, crop.top),
        width: edgeLen,
        height: thickness,
      ),
    );
    drawEdgeBar(
      Rect.fromCenter(
        center: Offset(crop.center.dx, crop.bottom),
        width: edgeLen,
        height: thickness,
      ),
    );
    // Left & right vertical bars.
    drawEdgeBar(
      Rect.fromCenter(
        center: Offset(crop.left, crop.center.dy),
        width: thickness,
        height: edgeLen,
      ),
    );
    drawEdgeBar(
      Rect.fromCenter(
        center: Offset(crop.right, crop.center.dy),
        width: thickness,
        height: edgeLen,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect ||
        oldDelegate.accentColor != accentColor;
  }
}
