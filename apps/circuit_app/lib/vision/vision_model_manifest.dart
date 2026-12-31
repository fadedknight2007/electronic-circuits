import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Canonical v1 22-class order strictly matching `SPEC_VISION_ONDEVICE.md`.
const List<String> kVisionClassesV1 = <String>[
  'resistor_h',
  'resistor_v',
  'vsrc_up',
  'vsrc_right',
  'vsrc_down',
  'vsrc_left',
  'isrc_up',
  'isrc_right',
  'isrc_down',
  'isrc_left',
  'dvsrc_up',
  'dvsrc_right',
  'dvsrc_down',
  'dvsrc_left',
  'disrc_up',
  'disrc_right',
  'disrc_down',
  'disrc_left',
  'ground',
  'junction',
  'text',
  'unsupported',
];

/// Parsed and validated detector model manifest matching `SPEC_VISION_ONDEVICE.md`.
class VisionModelManifest {
  const VisionModelManifest({
    required this.version,
    required this.inputSize,
    required this.inputName,
    required this.outputName,
    required this.classes,
    required this.sha256Hex,
    required this.sizeBytes,
    required this.modelFile,
  });

  static const int expectedVersion = 1;
  static const int expectedInputSize = 640;

  final int version;
  final int inputSize;
  final String inputName;
  final String outputName;
  final List<String> classes;
  final String sha256Hex;
  final int? sizeBytes;
  final String? modelFile;

  /// Parses [jsonString] and validates schema version, input size `S = 640`,
  /// and exact 22-class order.
  factory VisionModelManifest.parseAndValidate(String jsonString) {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map) {
      throw const FormatException('Manifest must be a JSON object.');
    }

    final version = decoded['version'];
    if (version is! int || version != expectedVersion) {
      throw FormatException(
        'Unsupported manifest version: $version (expected $expectedVersion).',
      );
    }

    final inputSize = decoded['S'];
    if (inputSize is! int || inputSize != expectedInputSize) {
      throw FormatException(
        'Unexpected manifest input size S: $inputSize (expected $expectedInputSize).',
      );
    }

    final rawClasses = decoded['classes'];
    if (rawClasses is! List || rawClasses.length != kVisionClassesV1.length) {
      throw FormatException(
        'Manifest classes must contain exactly ${kVisionClassesV1.length} entries.',
      );
    }
    final classes = <String>[];
    for (var i = 0; i < rawClasses.length; i++) {
      final entry = rawClasses[i];
      if (entry is! String || entry != kVisionClassesV1[i]) {
        throw FormatException(
          'Manifest class mismatch at index $i: got "$entry", expected "${kVisionClassesV1[i]}".',
        );
      }
      classes.add(entry);
    }

    final shaRaw = decoded['sha256'];
    if (shaRaw is! String || !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(shaRaw)) {
      throw FormatException('Invalid or missing manifest sha256: "$shaRaw".');
    }

    final inputName = decoded['input_name'];
    final outputName = decoded['output_name'];
    final sizeBytes = decoded['size_bytes'];
    final modelFile = decoded['model_file'];

    return VisionModelManifest(
      version: version,
      inputSize: inputSize,
      inputName: inputName is String && inputName.isNotEmpty
          ? inputName
          : 'images',
      outputName: outputName is String && outputName.isNotEmpty
          ? outputName
          : 'output',
      classes: List<String>.unmodifiable(classes),
      sha256Hex: shaRaw.toLowerCase(),
      sizeBytes: sizeBytes is int ? sizeBytes : null,
      modelFile: modelFile is String ? modelFile : null,
    );
  }

  /// Verifies the SHA-256 digest (and optional byte length) of [modelBytes].
  void verifyModelBytes(Uint8List modelBytes) {
    if (sizeBytes != null && modelBytes.length != sizeBytes) {
      throw StateError(
        'ONNX model size mismatch: expected $sizeBytes bytes, got ${modelBytes.length}.',
      );
    }
    final digest = sha256.convert(modelBytes).toString().toLowerCase();
    if (digest != sha256Hex) {
      throw StateError(
        'ONNX model SHA-256 mismatch: expected $sha256Hex, got $digest.',
      );
    }
  }
}
