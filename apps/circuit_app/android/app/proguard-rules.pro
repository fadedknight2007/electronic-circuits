# ONNX Runtime Java/JNI bindings
# libonnxruntime4j_jni.so resolves classes such as OrtException, OrtProvider,
# and OrtUtil by name via JNI FindClass, so R8 must not strip or rename them.
-keep class ai.onnxruntime.** { *; }
-dontwarn ai.onnxruntime.**

# flutter_onnxruntime plugin bridge (note: package name has no underscore).
-keep class com.masicai.flutteronnxruntime.** { *; }
-dontwarn com.masicai.flutteronnxruntime.**

# Preserve JNI native method names across plugins (including package:jni).
-keepclasseswithmembernames class * {
    native <methods>;
}
