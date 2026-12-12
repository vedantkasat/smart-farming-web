# R8 rules for the release build (on top of proguard-android-optimize.txt and
# the rules each library ships).

# LiteRT (TensorFlow Lite). tflite_flutter calls its native library through
# Dart FFI, and that library looks up some Java classes by name over JNI, which
# R8 cannot see. Keep them, and don't fail on the GPU delegate classes the app
# never uses.
-keep class org.tensorflow.lite.** { *; }
-keep class com.google.ai.edge.litert.** { *; }
-dontwarn org.tensorflow.lite.**
-dontwarn com.google.ai.edge.litert.**
