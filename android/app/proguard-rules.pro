# vendor/audio_service starts a headless engine and installs the startup
# channels through Class.forName("...StartupPlugins").getMethod("install").
-keep class com.muselo.app.flutter.StartupPlugins { public static void install(io.flutter.embedding.engine.FlutterEngine); }

# R8 (observed with AGP 8.7.3) miscompiles Flutter's AccessibilityBridge.performAction: it
# unboxes a nullable Boolean helper result into an int tri-state (-1/0/1) and
# returns it as boolean, so ART rejects io.flutter.view.AccessibilityBridge with
# VerifyError and the release app crashes on launch (seen 2026-12-03, API 35).
-keep class io.flutter.view.AccessibilityBridge { *; }
-keep class io.flutter.view.AccessibilityBridge$* { *; }

# Tika is excluded (see build.gradle.kts); file_picker's saveFile is not used on Android.
-dontwarn org.apache.tika.**
