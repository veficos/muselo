# jaudiotagger (反射加载)
-keep class org.jaudiotagger.** { *; }
-dontwarn org.jaudiotagger.**
-dontwarn java.awt.**
-dontwarn javax.imageio.**
-dontwarn javax.swing.**

# 原生模块由 FlutterBridge 通过 Class.forName + 反射(@ReactMethod) 注册，release 混淆/裁剪会导致启动即崩溃
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
-keep class com.facebook.react.** { *; }
-keep class com.muselo.app.** { *; }
-keep class com.localmediametadata.** { *; }
-keep class com.reactnativecommunity.clipboard.** { *; }
-keep class com.ocetnik.timer.** { *; }
-keepclassmembers class * {
    @com.facebook.react.bridge.ReactMethod *;
}

# OkHttp 4.9.2 probes these optional JVM TLS providers before using them.
# Its bundled consumer rules predate R8's missing-class errors for these APIs.
-dontwarn org.bouncycastle.jsse.BCSSLParameters
-dontwarn org.bouncycastle.jsse.BCSSLSocket
-dontwarn org.bouncycastle.jsse.provider.BouncyCastleJsseProvider
-dontwarn org.conscrypt.Conscrypt$Version
-dontwarn org.conscrypt.Conscrypt
-dontwarn org.conscrypt.ConscryptHostnameVerifier
-dontwarn org.openjsse.javax.net.ssl.SSLParameters
-dontwarn org.openjsse.javax.net.ssl.SSLSocket
-dontwarn org.openjsse.net.ssl.OpenJSSE

-keep class com.muselo.app.flutter.ScriptNetworkingModule { *; }

# Locked react-native-file-system is registered through FlutterBridge reflection.
-keep class com.filesystem.** { *; }

# R8 (observed with AGP 8.7.3) miscompiles Flutter's AccessibilityBridge.performAction: it
# unboxes a nullable Boolean helper result into an int tri-state (-1/0/1) and
# returns it as boolean, so ART rejects io.flutter.view.AccessibilityBridge with
# VerifyError and the release app crashes on launch (seen 2026-12-03, API 35).
-keep class io.flutter.view.AccessibilityBridge { *; }
-keep class io.flutter.view.AccessibilityBridge$* { *; }
