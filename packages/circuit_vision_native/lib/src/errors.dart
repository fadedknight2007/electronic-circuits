/// Error codes emitted by the native vision pipeline.
enum VisionNativeErrorCode {
  unsupportedFormat,
  decodeFailed,
  invalidCrop,
  emptyImage,
  processingFailed,
}

/// Typed exception carrying a user-facing Persian message alongside technical
/// details for debug logging.
class VisionNativeException implements Exception {
  const VisionNativeException(this.code, this.persianMessage, {this.detail});

  final VisionNativeErrorCode code;
  final String persianMessage;
  final String? detail;

  @override
  String toString() {
    if (detail == null || detail!.isEmpty) {
      return 'VisionNativeException(${code.name}): $persianMessage';
    }
    return 'VisionNativeException(${code.name}): $persianMessage [$detail]';
  }
}
