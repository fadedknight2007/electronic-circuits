package io.github.fadedknight2007.circuitapp

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            STORAGE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getFilesDir" -> result.success(applicationContext.filesDir.absolutePath)
                else -> result.notImplemented()
            }
        }
    }

    companion object {
        private const val STORAGE_CHANNEL = "io.github.fadedknight2007.circuitapp/storage"
    }
}
