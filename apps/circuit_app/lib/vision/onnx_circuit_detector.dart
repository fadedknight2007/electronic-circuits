import 'dart:io';
import 'dart:typed_data';

import 'package:circuit_vision_native/circuit_vision_native.dart'
    show LetterboxInput;
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'circuit_detector.dart';
import 'vision_model_manifest.dart';
import 'yolox_circuit_decoder.dart';

/// Production on-device detector backed by `flutter_onnxruntime: 1.10.0`.
///
/// Loads `yolox_nano_circuit22_v1.onnx` + `.manifest.json` from bundled
/// Flutter assets (100% offline on Android & Windows), verifies schema version,
/// `S = 640`, exact 22 classes, and exact SHA-256 once, writes the verified
/// bytes atomically to a hash-tagged temp file, and caches the `OrtSession`
/// configured with `intraOpNumThreads: 4, interOpNumThreads: 1`.
class OnnxCircuitDetector implements CircuitDetector {
  OnnxCircuitDetector({
    this.modelAssetPath = defaultModelAssetPath,
    this.manifestAssetPath = defaultManifestAssetPath,
    this.intraOpNumThreads = defaultIntraOpNumThreads,
    this.interOpNumThreads = 1,
    AssetBundle? assetBundle,
  }) : _bundle = assetBundle ?? rootBundle;

  static const String defaultModelAssetPath =
      'assets/models/yolox_nano_circuit22_v1.onnx';
  static const String defaultManifestAssetPath =
      'assets/models/yolox_nano_circuit22_v1.manifest.json';
  static const int defaultIntraOpNumThreads = 4;

  final String modelAssetPath;
  final String manifestAssetPath;
  final int intraOpNumThreads;
  final int interOpNumThreads;
  final AssetBundle _bundle;

  final OnnxRuntime _ort = OnnxRuntime();
  OrtSession? _session;
  VisionModelManifest? _manifest;
  Future<void>? _initFuture;
  bool _disposed = false;

  /// Safely flattens ONNX Runtime output payloads (`Float32List`, `Float64List`,
  /// `List<double>`, `List<num>`, or arbitrarily nested `List<dynamic>`) into a
  /// flat `List<num>` without fragile `as` casts.
  @visibleForTesting
  static List<num> flattenOutputToNums(Object? raw) {
    if (raw == null) {
      throw const FormatException('ONNX output payload is null.');
    }
    if (raw is Float32List) {
      return raw;
    }
    if (raw is Float64List) {
      return raw;
    }
    if (raw is List<num>) {
      return raw;
    }
    if (raw is List) {
      final out = <num>[];
      _appendNestedNums(raw, out);
      return out;
    }
    if (raw is Iterable) {
      final out = <num>[];
      for (final item in raw) {
        if (item is num) {
          out.add(item);
        } else if (item is List) {
          _appendNestedNums(item, out);
        } else {
          throw FormatException(
            'Unexpected non-numeric element in ONNX output: ${item.runtimeType}.',
          );
        }
      }
      return out;
    }
    throw FormatException(
      'Unsupported ONNX output container type: ${raw.runtimeType}.',
    );
  }

  static void _appendNestedNums(List<dynamic> list, List<num> out) {
    for (final item in list) {
      if (item is num) {
        out.add(item);
      } else if (item is List) {
        _appendNestedNums(item, out);
      } else {
        throw FormatException(
          'Unexpected non-numeric element in ONNX output: ${item.runtimeType}.',
        );
      }
    }
  }

  Future<void> _ensureInitialized() {
    if (_disposed) {
      throw const CircuitDetectorException(
        stage: 'session_init',
        cause: 'OnnxCircuitDetector has been disposed.',
      );
    }
    return _initFuture ??= _init().catchError((Object e) {
      // Allow a subsequent scan attempt to retry initialization cleanly.
      _initFuture = null;
      throw e;
    });
  }

  Future<void> _init() async {
    final VisionModelManifest manifest;
    try {
      final manifestText = await _bundle.loadString(manifestAssetPath);
      manifest = VisionModelManifest.parseAndValidate(manifestText);
    } on CircuitDetectorException {
      rethrow;
    } catch (e) {
      throw CircuitDetectorException(stage: 'manifest', cause: e);
    }

    final Uint8List modelBytes;
    try {
      final modelByteData = await _bundle.load(modelAssetPath);
      modelBytes = modelByteData.buffer.asUint8List(
        modelByteData.offsetInBytes,
        modelByteData.lengthInBytes,
      );
    } on CircuitDetectorException {
      rethrow;
    } catch (e) {
      throw CircuitDetectorException(stage: 'asset_load', cause: e);
    }

    try {
      manifest.verifyModelBytes(modelBytes);
    } on CircuitDetectorException {
      rethrow;
    } catch (e) {
      throw CircuitDetectorException(stage: 'sha256_verify', cause: e);
    }

    final options = OrtSessionOptions(
      intraOpNumThreads: intraOpNumThreads,
      interOpNumThreads: interOpNumThreads,
      providers: const [OrtProvider.CPU],
    );

    final OrtSession session;
    String? tempModelPath;
    try {
      tempModelPath = await _materializeVerifiedModel(manifest, modelBytes);
    } catch (e) {
      debugPrint(
        '[V2c ORT] Temp materialization failed, falling back to asset: $e',
      );
      tempModelPath = null;
    }

    try {
      if (tempModelPath != null) {
        session = await _ort.createSession(tempModelPath, options: options);
      } else {
        session = await _ort.createSessionFromAsset(
          modelAssetPath,
          options: options,
        );
      }
    } catch (e) {
      throw CircuitDetectorException(
        stage: 'session_init',
        cause: e,
        detail: tempModelPath != null
            ? 'modelPath=$tempModelPath'
            : 'asset=$modelAssetPath',
      );
    }

    if (_disposed) {
      await session.close();
      return;
    }
    _manifest = manifest;
    _session = session;
    debugPrint(
      '[V2c ORT] Ready: $modelAssetPath (S=${manifest.inputSize}, '
      'inputs=${session.inputNames}, outputs=${session.outputNames}, '
      'threads=$intraOpNumThreads, sha256=verified)',
    );
  }

  Future<String> _materializeVerifiedModel(
    VisionModelManifest manifest,
    Uint8List modelBytes,
  ) async {
    final hashPrefix = manifest.sha256Hex.substring(0, 12);
    final dir = Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}circuit_vision_models',
    );
    await dir.create(recursive: true);
    final target = File(
      '${dir.path}${Platform.pathSeparator}yolox_nano_$hashPrefix.onnx',
    );
    if (await target.exists()) {
      final stat = await target.stat();
      if (stat.size == modelBytes.length) {
        return target.path;
      }
    }
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(modelBytes, flush: true);
    try {
      await tmp.rename(target.path);
    } on FileSystemException {
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(target.path);
    }
    return target.path;
  }

  @override
  Future<DetectionRunResult> detect(
    LetterboxInput input, {
    double confThreshold = YoloxCircuitDecoder.defaultConfThreshold,
  }) async {
    await _ensureInitialized();
    final session = _session;
    final manifest = _manifest;
    if (session == null || manifest == null) {
      throw const CircuitDetectorException(
        stage: 'session_init',
        cause: 'ONNX detector session is not initialized.',
      );
    }

    final expectedElements = 3 * manifest.inputSize * manifest.inputSize;
    if (input.inputSize != manifest.inputSize) {
      throw CircuitDetectorException(
        stage: 'tensor_prep',
        cause: ArgumentError(
          'Expected inputSize=${manifest.inputSize}, got ${input.inputSize}.',
        ),
      );
    }
    if (input.tensor.length != expectedElements) {
      throw CircuitDetectorException(
        stage: 'tensor_prep',
        cause: ArgumentError(
          'Expected tensor length $expectedElements, got ${input.tensor.length}.',
        ),
      );
    }

    OrtValue? inputTensor;
    Map<String, OrtValue>? outputs;
    try {
      final onnxSw = Stopwatch()..start();
      try {
        inputTensor = await OrtValue.fromList(input.tensor, [
          1,
          3,
          manifest.inputSize,
          manifest.inputSize,
        ]);
      } catch (e) {
        throw CircuitDetectorException(
          stage: 'tensor_prep',
          cause: e,
          detail: 'shape=[1, 3, ${manifest.inputSize}, ${manifest.inputSize}]',
        );
      }

      final Object? rawOutput;
      try {
        final inputName = session.inputNames.contains(manifest.inputName)
            ? manifest.inputName
            : session.inputNames.first;
        outputs = await session.run({inputName: inputTensor});
        final outputName = outputs.containsKey(manifest.outputName)
            ? manifest.outputName
            : (session.outputNames.isNotEmpty &&
                      outputs.containsKey(session.outputNames.first)
                  ? session.outputNames.first
                  : outputs.keys.first);
        final outVal = outputs[outputName]!;
        rawOutput = await outVal.asFlattenedList();
      } on CircuitDetectorException {
        rethrow;
      } catch (e) {
        throw CircuitDetectorException(
          stage: 'inference',
          cause: e,
          detail: 'inputs=${session.inputNames} outputs=${session.outputNames}',
        );
      }
      onnxSw.stop();

      final decodeSw = Stopwatch()..start();
      final DecodedCircuitDetections decoded;
      try {
        final flatNums = flattenOutputToNums(rawOutput);
        decoded = YoloxCircuitDecoder.decode(
          flatNums,
          scale: input.scale,
          srcWidth: input.srcWidth,
          srcHeight: input.srcHeight,
          confThreshold: confThreshold,
        );
      } on CircuitDetectorException {
        rethrow;
      } catch (e) {
        throw CircuitDetectorException(
          stage: 'decode',
          cause: e,
          detail: 'rawType=${rawOutput.runtimeType}',
        );
      }
      decodeSw.stop();

      debugPrint(
        '[V2c detect] onnx=${onnxSw.elapsedMilliseconds}ms, '
        'decode=${decodeSw.elapsedMilliseconds}ms, '
        'comp=${decoded.components.length}, junc=${decoded.junctions.length}, '
        'text=${decoded.texts.length}, supp=${decoded.suppressedByComponentNms}',
      );

      return DetectionRunResult(
        decoded: decoded,
        onnxMs: onnxSw.elapsedMilliseconds,
        decodeMs: decodeSw.elapsedMilliseconds,
      );
    } finally {
      if (outputs != null) {
        for (final val in outputs.values) {
          await val.dispose();
        }
      }
      if (inputTensor != null) {
        await inputTensor.dispose();
      }
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final session = _session;
    _session = null;
    if (session != null) {
      await session.close();
    }
  }
}
