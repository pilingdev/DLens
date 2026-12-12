# TensorFlow Lite / LiteRT keep rules
-keep class org.tensorflow.lite.** { *; }
-keep class com.google.ai.edge.litert.** { *; }
-keep interface org.tensorflow.lite.** { *; }
-dontwarn org.tensorflow.lite.**
-dontwarn com.google.ai.edge.litert.**

# Firebase (Auth / Firestore / Core) — models and callbacks are accessed reflectively.
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-keepattributes Signature
-keepattributes *Annotation*
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# Flutter and FlutterFire keep rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Hive is implemented in Dart and has no Android classes to keep.
# The plugins that Hive uses (hive_flutter, path_provider) communicate via Flutter channels,
# so no additional R8 rules are required for Hive.

# Play Core — referenced by Flutter's deferred components but not used in this app.
# Suppress R8 missing-class errors for the entire Play Core split-install API.
-dontwarn com.google.android.play.core.splitcompat.SplitCompatApplication
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**
