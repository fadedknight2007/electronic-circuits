import 'dart:typed_data';

import 'errors.dart';

/// Supported input image container formats in V2b.
enum SupportedImageFormat { jpeg, png }

/// Validates JPEG or PNG magic bytes without trusting file extensions.
SupportedImageFormat detectSupportedImageFormat(Uint8List bytes) {
  if (bytes.isEmpty) {
    throw const VisionNativeException(
      VisionNativeErrorCode.emptyImage,
      'فایل تصویر خالی است. لطفاً یک تصویر JPEG یا PNG معتبر انتخاب کنید.',
    );
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return SupportedImageFormat.jpeg;
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return SupportedImageFormat.png;
  }
  throw const VisionNativeException(
    VisionNativeErrorCode.unsupportedFormat,
    'فرمت فایل پشتیبانی نمی‌شود. فقط تصاویر JPEG و PNG مجاز هستند.',
  );
}

/// Reads the TIFF EXIF orientation tag (`0x0112`) from a JPEG buffer.
///
/// Returns a value in `1..8` (`1` = upright/normal). Returns `1` for PNGs,
/// JPEGs without EXIF orientation metadata, or malformed APP1 segments.
int parseExifOrientation(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) {
    return 1;
  }

  var offset = 2;
  while (offset + 3 < bytes.length) {
    if (bytes[offset] != 0xFF) {
      return 1;
    }
    // Skip any fill 0xFF bytes.
    while (offset < bytes.length && bytes[offset] == 0xFF) {
      offset++;
    }
    if (offset >= bytes.length) {
      return 1;
    }
    final marker = bytes[offset++];
    // Start of scan (SOS) or End of image (EOI): stop scanning metadata.
    if (marker == 0xDA || marker == 0xD9) {
      return 1;
    }
    // Standalone markers without payload length.
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      continue;
    }
    if (offset + 1 >= bytes.length) {
      return 1;
    }
    final segLength = (bytes[offset] << 8) | bytes[offset + 1];
    if (segLength < 2 || offset + segLength > bytes.length) {
      return 1;
    }
    final payloadStart = offset + 2;
    final payloadLength = segLength - 2;

    if (marker == 0xE1 &&
        payloadLength >= 14 &&
        bytes[payloadStart] == 0x45 && // 'E'
        bytes[payloadStart + 1] == 0x78 && // 'x'
        bytes[payloadStart + 2] == 0x69 && // 'i'
        bytes[payloadStart + 3] == 0x66 && // 'f'
        bytes[payloadStart + 4] == 0x00 &&
        bytes[payloadStart + 5] == 0x00) {
      return _parseTiffOrientation(bytes, payloadStart + 6, payloadLength - 6);
    }

    offset += segLength;
  }
  return 1;
}

int _parseTiffOrientation(Uint8List bytes, int tiffStart, int tiffLength) {
  if (tiffLength < 8) return 1;
  final b0 = bytes[tiffStart];
  final b1 = bytes[tiffStart + 1];
  final bool littleEndian;
  if (b0 == 0x49 && b1 == 0x49) {
    littleEndian = true; // 'II'
  } else if (b0 == 0x4D && b1 == 0x4D) {
    littleEndian = false; // 'MM'
  } else {
    return 1;
  }

  int readU16(int relOffset) {
    final p = tiffStart + relOffset;
    if (littleEndian) {
      return bytes[p] | (bytes[p + 1] << 8);
    }
    return (bytes[p] << 8) | bytes[p + 1];
  }

  int readU32(int relOffset) {
    final p = tiffStart + relOffset;
    if (littleEndian) {
      return bytes[p] |
          (bytes[p + 1] << 8) |
          (bytes[p + 2] << 16) |
          (bytes[p + 3] << 24);
    }
    return (bytes[p] << 24) |
        (bytes[p + 1] << 16) |
        (bytes[p + 2] << 8) |
        bytes[p + 3];
  }

  if (readU16(2) != 42) return 1;
  final ifd0Offset = readU32(4);
  if (ifd0Offset < 8 || ifd0Offset + 2 > tiffLength) return 1;

  final entryCount = readU16(ifd0Offset);
  for (var i = 0; i < entryCount; i++) {
    final entryOffset = ifd0Offset + 2 + i * 12;
    if (entryOffset + 12 > tiffLength) return 1;
    final tag = readU16(entryOffset);
    if (tag == 0x0112) {
      final type = readU16(entryOffset + 2);
      final count = readU32(entryOffset + 4);
      if (type == 3 && count == 1) {
        final value = readU16(entryOffset + 8);
        if (value >= 1 && value <= 8) {
          return value;
        }
      }
      return 1;
    }
  }
  return 1;
}
