import 'dart:typed_data';

import 'package:circuit_vision_native/circuit_vision_native.dart';
import 'package:dartcv4/dartcv.dart' as cv;
import 'package:test/test.dart';

/// Builds a valid JPEG APP1 EXIF segment containing TIFF Orientation tag `0x0112`.
Uint8List _buildExifApp1(int orientation, {required bool littleEndian}) {
  final tiff = ByteData(26);
  // Byte order: 'II' (0x4949) or 'MM' (0x4D4D)
  if (littleEndian) {
    tiff.setUint8(0, 0x49);
    tiff.setUint8(1, 0x49);
    tiff.setUint16(2, 42, Endian.little);
    tiff.setUint32(4, 8, Endian.little); // IFD0 offset
    tiff.setUint16(8, 1, Endian.little); // 1 directory entry
    tiff.setUint16(10, 0x0112, Endian.little); // Orientation tag
    tiff.setUint16(12, 3, Endian.little); // SHORT
    tiff.setUint32(14, 1, Endian.little); // count = 1
    tiff.setUint16(18, orientation, Endian.little);
    tiff.setUint16(20, 0, Endian.little);
    tiff.setUint32(22, 0, Endian.little); // next IFD = 0
  } else {
    tiff.setUint8(0, 0x4D);
    tiff.setUint8(1, 0x4D);
    tiff.setUint16(2, 42, Endian.big);
    tiff.setUint32(4, 8, Endian.big);
    tiff.setUint16(8, 1, Endian.big);
    tiff.setUint16(10, 0x0112, Endian.big);
    tiff.setUint16(12, 3, Endian.big);
    tiff.setUint32(14, 1, Endian.big);
    tiff.setUint16(18, orientation, Endian.big);
    tiff.setUint16(20, 0, Endian.big);
    tiff.setUint32(22, 0, Endian.big);
  }

  final payload = BytesBuilder()
    ..add(const [0x45, 0x78, 0x69, 0x66, 0x00, 0x00]) // "Exif\0\0"
    ..add(tiff.buffer.asUint8List());
  final payloadBytes = payload.toBytes();
  final segLen = payloadBytes.length + 2;

  return (BytesBuilder()
        ..add(const [0xFF, 0xE1])
        ..add([(segLen >> 8) & 0xFF, segLen & 0xFF])
        ..add(payloadBytes))
      .toBytes();
}

/// Inserts an EXIF APP1 orientation segment immediately after JPEG SOI (`FF D8`).
Uint8List _injectExifOrientation(
  Uint8List jpegBytes,
  int orientation, {
  bool littleEndian = true,
}) {
  expect(jpegBytes[0], 0xFF);
  expect(jpegBytes[1], 0xD8);
  final app1 = _buildExifApp1(orientation, littleEndian: littleEndian);
  return (BytesBuilder()
        ..add(jpegBytes.sublist(0, 2))
        ..add(app1)
        ..add(jpegBytes.sublist(2)))
      .toBytes();
}

Uint8List _makeAsymmetricJpegWithExif(
  int orientation, {
  bool littleEndian = true,
}) {
  // Raw encoded image is 320x160 (landscape):
  // - Red marker square at top-left (x: 0..40, y: 0..40)
  // - Horizontal black line near the top edge: (x: 60..280, y: 24)
  final canvas = cv.Mat.fromScalar(
    160,
    320,
    cv.MatType.CV_8UC3,
    cv.Scalar(255, 255, 255, 0),
  );
  try {
    cv.rectangle(
      canvas,
      cv.Rect(0, 0, 40, 40),
      cv.Scalar(0, 0, 255, 0), // Red in BGR
      thickness: -1,
    );
    cv.line(
      canvas,
      cv.Point(60, 24),
      cv.Point(280, 24),
      cv.Scalar(0, 0, 0, 0),
      thickness: 4,
    );
    final (ok, jpg) = cv.imencode('.jpg', canvas);
    expect(ok, isTrue);
    return _injectExifOrientation(jpg, orientation, littleEndian: littleEndian);
  } finally {
    canvas.dispose();
  }
}

void main() {
  group('Format validation and Persian error messages', () {
    test('empty buffer throws Persian VisionNativeException', () {
      expect(
        () => preparePreviewSyncForTest(Uint8List(0)),
        throwsA(
          isA<VisionNativeException>()
              .having((e) => e.code, 'code', VisionNativeErrorCode.emptyImage)
              .having((e) => e.persianMessage, 'msg', contains('خالی')),
        ),
      );
    });

    test('unsupported format (GIF/random bytes) throws Persian error', () {
      final gifHeader = Uint8List.fromList('GIF89a......'.codeUnits);
      expect(
        () => extractLinesSyncForTest(gifHeader),
        throwsA(
          isA<VisionNativeException>()
              .having(
                (e) => e.code,
                'code',
                VisionNativeErrorCode.unsupportedFormat,
              )
              .having((e) => e.persianMessage, 'msg', contains('JPEG و PNG')),
        ),
      );
    });

    test('corrupt JPEG bytes throw Persian decode error', () {
      final corruptJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
      expect(
        () => extractLinesSyncForTest(corruptJpeg),
        throwsA(
          isA<VisionNativeException>()
              .having((e) => e.code, 'code', VisionNativeErrorCode.decodeFailed)
              .having((e) => e.persianMessage, 'msg', contains('خراب')),
        ),
      );
    });

    test('corrupt PNG bytes throw Persian decode error', () {
      final corruptPng = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // valid magic
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // truncated IHDR
      ]);
      expect(
        () => preparePreviewSyncForTest(corruptPng),
        throwsA(
          isA<VisionNativeException>()
              .having((e) => e.code, 'code', VisionNativeErrorCode.decodeFailed)
              .having((e) => e.persianMessage, 'msg', contains('خراب')),
        ),
      );
    });
  });

  group('EXIF orientation alignment', () {
    test('parses orientation=6 for both little-endian and big-endian TIFF', () {
      final le = _makeAsymmetricJpegWithExif(6, littleEndian: true);
      final be = _makeAsymmetricJpegWithExif(6, littleEndian: false);
      expect(parseExifOrientation(le), 6);
      expect(parseExifOrientation(be), 6);
    });

    test(
      'orientation=6 JPEG produces upright 160x320 preview and matches OpenCV default',
      () {
        final exifJpeg = _makeAsymmetricJpegWithExif(6, littleEndian: true);

        // Verify preview result (orientation-neutral PNG for Flutter overlay).
        final preview = preparePreviewSyncForTest(exifJpeg);
        expect(preview.exifOrientation, 6);
        expect(preview.fullWidth, 160);
        expect(preview.fullHeight, 320);
        expect(preview.previewWidth, 160);
        expect(preview.previewHeight, 320);
        // Returned PNG must itself be orientation-neutral (EXIF = 1).
        expect(parseExifOrientation(preview.previewBytes), 1);

        // Decode the returned preview PNG and verify red marker rotated 90° CW
        // from top-left (raw) to top-right (upright).
        final decodedPreview = cv.imdecode(
          preview.previewBytes,
          cv.IMREAD_COLOR,
        );
        final defaultOpenCv = cv.imdecode(exifJpeg, cv.IMREAD_COLOR);
        try {
          expect(decodedPreview.cols, 160);
          expect(decodedPreview.rows, 320);
          // Confirm default OpenCV IMREAD_COLOR produces the exact same orientation.
          expect(defaultOpenCv.cols, 160);
          expect(defaultOpenCv.rows, 320);

          // Top-right corner should be strongly red (BGR: low B/G, high R).
          final tr = decodedPreview.at<cv.Vec3b>(20, 140);
          expect(tr.val3, greaterThan(180));
          expect(tr.val1, lessThan(80));
          expect(tr.val2, lessThan(80));

          // Top-left corner should be white.
          final tl = decodedPreview.at<cv.Vec3b>(20, 20);
          expect(tl.val1, greaterThan(200));
          expect(tl.val2, greaterThan(200));
          expect(tl.val3, greaterThan(200));
        } finally {
          defaultOpenCv.dispose();
          decodedPreview.dispose();
        }

        // Raw horizontal line at y=24, x=60..280 must become a vertical line at
        // x = 160 - 1 - 24 = 135, y = 60..280 after 90° CW EXIF orientation!
        // (The red corner marker square's inner edges may also appear as short
        // segments near the top-right corner x=120..160, y=0..40.)
        final extraction = extractLinesSyncForTest(exifJpeg);
        expect(extraction.exifOrientation, 6);
        expect(extraction.width, 160);
        expect(extraction.height, 320);
        final targetSegs = extraction.segments.where((s) {
          final isVertical = (s.p2.x - s.p1.x).abs() < 5.0;
          final length = (s.p2.y - s.p1.y).abs();
          return isVertical && length > 150.0;
        }).toList();
        expect(
          targetSegs,
          hasLength(1),
          reason: 'Expected 1 long vertical wire in ${extraction.segments}',
        );
        final seg = targetSegs.single;
        expect(seg.p1.x, closeTo(135, 5.0));
        expect(seg.p2.x, closeTo(135, 5.0));
        final minY = seg.p1.y < seg.p2.y ? seg.p1.y : seg.p2.y;
        final maxY = seg.p1.y > seg.p2.y ? seg.p1.y : seg.p2.y;
        expect(minY, closeTo(60, 5.0));
        expect(maxY, closeTo(280, 5.0));
      },
    );

    test('orientation=3 (180°) and orientation=8 (90° CCW) align properly', () {
      final rot180 = _makeAsymmetricJpegWithExif(3);
      final p180 = preparePreviewSyncForTest(rot180);
      expect(p180.fullWidth, 320);
      expect(p180.fullHeight, 160);
      final m180 = cv.imdecode(p180.previewBytes, cv.IMREAD_COLOR);
      try {
        // Red marker moved from top-left to bottom-right.
        final br = m180.at<cv.Vec3b>(140, 300);
        expect(br.val3, greaterThan(180));
        expect(br.val1, lessThan(80));
      } finally {
        m180.dispose();
      }

      final rot270 = _makeAsymmetricJpegWithExif(8);
      final p270 = preparePreviewSyncForTest(rot270);
      expect(p270.fullWidth, 160);
      expect(p270.fullHeight, 320);
      final m270 = cv.imdecode(p270.previewBytes, cv.IMREAD_COLOR);
      try {
        // Red marker moved from top-left to bottom-left.
        final bl = m270.at<cv.Vec3b>(300, 20);
        expect(bl.val3, greaterThan(180));
        expect(bl.val1, lessThan(80));
      } finally {
        m270.dispose();
      }
    });
  });
}
