import 'package:circuit_vision_native/circuit_vision_native.dart'
    show LetterboxInput;
import 'package:flutter/services.dart' show PlatformException;

import 'yolox_circuit_decoder.dart';

/// Staged error raised by [CircuitDetector] implementations so UI diagnostics
/// and logs always report the exact failing stage and root exception.
class CircuitDetectorException implements Exception {
  const CircuitDetectorException({
    required this.stage,
    required this.cause,
    this.detail,
  });

  /// Stage identifier: e.g. `manifest`, `asset_load`, `sha256_verify`,
  /// `session_init`, `tensor_prep`, `inference`, or `decode`.
  final String stage;
  final Object cause;
  final String? detail;

  /// Concise single/multi-line technical summary suitable for display & copy.
  String get technicalSummary {
    final base = formatCause(cause);
    if (detail != null && detail!.trim().isNotEmpty) {
      return '[$stage] $base\n${detail!.trim()}';
    }
    return '[$stage] $base';
  }

  static String formatCause(Object error) {
    if (error is PlatformException) {
      final parts = <String>[
        'PlatformException(${error.code})',
        if (error.message != null && error.message!.trim().isNotEmpty)
          error.message!.trim(),
      ];
      final detailsStr = error.details?.toString().trim();
      if (detailsStr != null && detailsStr.isNotEmpty) {
        final firstLine = detailsStr.split('\n').first.trim();
        if (firstLine.isNotEmpty) {
          parts.add(firstLine);
        }
      }
      return parts.join(': ');
    }
    return '${error.runtimeType}: $error';
  }

  @override
  String toString() => technicalSummary;
}

/// Output of a single detector run on a cropped, upright image.
class DetectionRunResult {
  const DetectionRunResult({
    required this.decoded,
    required this.onnxMs,
    required this.decodeMs,
  });

  final DecodedCircuitDetections decoded;
  final int onnxMs;
  final int decodeMs;
}

/// Abstraction over on-device circuit symbol detection so widget tests can
/// inject a fast fake without loading native ONNX Runtime libraries.
abstract interface class CircuitDetector {
  Future<DetectionRunResult> detect(
    LetterboxInput input, {
    double confThreshold = YoloxCircuitDecoder.defaultConfThreshold,
  });

  Future<void> dispose();
}
