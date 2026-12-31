import 'package:circuit_vision_native/circuit_vision_native.dart'
    show LetterboxInput;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'circuit_detector.dart';
import 'vision_model_manifest.dart';
import 'yolox_circuit_decoder.dart';

/// Production on-device detector backed by `flutter_onnxruntime: 1.10.0`.
///
/// Loads `yolox_nano_circuit22_v1.onnx` + `.manifest.json` from bundled
/// Flutter assets (100% offline on Android & Windows), verifies schema version,
/// `S = 640`, exact 22 classes, and exact SHA-256 once, and caches the
/// `OrtSession` configured with `intraOpNumThreads: 4, interOpNumThreads: 1`.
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

  Future<void> _ensureInitialized() {
    if (_disposed) {
      throw StateError('OnnxCircuitDetector has been disposed.');
    }
    return _initFuture ??= _init();
  }

  Future<void> _init() async {
    final manifestText = await _bundle.loadString(manifestAssetPath);
    final manifest = VisionModelManifest.parseAndValidate(manifestText);

    final modelByteData = await _bundle.load(modelAssetPath);
    final modelBytes = modelByteData.buffer.asUint8List(
      modelByteData.offsetInBytes,
      modelByteData.lengthInBytes,
    );
    manifest.verifyModelBytes(modelBytes);

    final session = await _ort.createSessionFromAsset(
      modelAssetPath,
      options: OrtSessionOptions(
        intraOpNumThreads: intraOpNumThreads,
        interOpNumThreads: interOpNumThreads,
        providers: const [OrtProvider.CPU],
      ),
    );
    if (_disposed) {
      await session.close();
      return;
    }
    _manifest = manifest;
    _session = session;
    debugPrint(
      '[V2c ORT] Ready: $modelAssetPath (S=${manifest.inputSize}, '
      'threads=$intraOpNumThreads, sha256=verified)',
    );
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
      throw StateError('ONNX detector session is not initialized.');
    }
    if (input.inputSize != manifest.inputSize) {
      throw ArgumentError(
        'Expected inputSize=${manifest.inputSize}, got ${input.inputSize}.',
      );
    }

    OrtValue? inputTensor;
    Map<String, OrtValue>? outputs;
    try {
      final onnxSw = Stopwatch()..start();
      inputTensor = await OrtValue.fromList(input.tensor, [
        1,
        3,
        manifest.inputSize,
        manifest.inputSize,
      ]);
      outputs = await session.run({manifest.inputName: inputTensor});
      final outVal = outputs[manifest.outputName] ?? outputs.values.first;
      final flatDynamic = await outVal.asFlattenedList();
      onnxSw.stop();

      final decodeSw = Stopwatch()..start();
      final flatNums = List<num>.generate(
        flatDynamic.length,
        (i) => flatDynamic[i] as num,
        growable: false,
      );
      final decoded = YoloxCircuitDecoder.decode(
        flatNums,
        scale: input.scale,
        srcWidth: input.srcWidth,
        srcHeight: input.srcHeight,
        confThreshold: confThreshold,
      );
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
