import 'package:circuit_vision_native/circuit_vision_native.dart'
    show LetterboxInput;

import 'yolox_circuit_decoder.dart';

/// Result of one on-device detector inference + decoding pass.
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

/// Abstract on-device circuit detector interface so widget tests inject a fast
/// fake without loading native ONNX Runtime on Linux CI.
abstract class CircuitDetector {
  Future<DetectionRunResult> detect(
    LetterboxInput input, {
    double confThreshold = YoloxCircuitDecoder.defaultConfThreshold,
  });

  Future<void> dispose();
}
