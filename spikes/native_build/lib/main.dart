import 'package:flutter/material.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:dartcv4/dartcv.dart' as cv;

void main() {
  runApp(const SpikeApp());
}

class SpikeApp extends StatefulWidget {
  const SpikeApp({super.key});

  @override
  State<SpikeApp> createState() => _SpikeAppState();
}

class _SpikeAppState extends State<SpikeApp> {
  String _status = 'در حال بررسی...';

  @override
  void initState() {
    super.initState();
    _checkNativeLibs();
  }

  Future<void> _checkNativeLibs() async {
    try {
      final mat = cv.Mat.zeros(10, 10, cv.MatType.CV_8UC1);
      final ort = OnnxRuntime();
      final providers = await ort.getAvailableProviders();
      mat.dispose();
      setState(() {
        _status = 'موفق ✅\nOpenCV Mat ساخته شد.\nONNX Providers: $providers';
      });
    } catch (e) {
      setState(() {
        _status = 'خطا ❌\n$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_status, textAlign: TextAlign.center),
          ),
        ),
      ),
    );
  }
}
