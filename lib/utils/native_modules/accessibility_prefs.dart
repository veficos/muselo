import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// 原生实现：iOS 在 muselo_native_ios 插件（MuseloNativeIosPlugin.swift 的 AccessibilityPrefs），
// macOS 在 macos/Runner/MainFlutterWindow.swift。其他平台没有这个通道。
const _channel = MethodChannel('com.muselo.app/accessibility');

/// 系统「降低透明度」开关（iOS Reduce Transparency / macOS 减少透明度）。
///
/// Flutter 的 MediaQuery 只提供「增强对比度」，没有降低透明度，所以由原生上报。
/// Android / Windows / Linux 没有对应开关（或通道不存在），始终为 false。
final ValueNotifier<bool> reduceTransparency = ValueNotifier<bool>(false);

bool _initialized = false;

// 只有 iOS / macOS 有原生实现。
bool get _supported =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

/// 启动时读取一次当前值并监听变化；只初始化一次。任何失败（通道缺失、旧版原生端）都视为未开启，不影响启动。
Future<void> initAccessibilityPrefs() async {
  if (_initialized || !_supported) return;
  _initialized = true;
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'reduceTransparencyChanged') reduceTransparency.value = call.arguments == true;
    return null;
  });
  try {
    reduceTransparency.value = await _channel.invokeMethod<bool>('getReduceTransparency') ?? false;
  } on MissingPluginException {
    // 原生端未注册，保持 false。
  } on PlatformException {
    // 原生端报错，保持 false。
  }
}
