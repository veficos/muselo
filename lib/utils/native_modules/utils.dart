import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

import '../../config/global_data.dart';
import 'app_state.dart';

// 杂项原生工具通道（主要为 Android 实现）：退出、屏幕常亮、权限、分享、系统信息与窗口尺寸等。

const _channel = MethodChannel('com.muselo.app/utils');
const _eventChannel = EventChannel('com.muselo.app/utils_event');

/// 按系统格式输出日志时间（Android）。
Future<String> formatLogTime(int milliseconds) async =>
    (await _channel.invokeMethod<String>('formatLogTime', [milliseconds]))!;

Stream<dynamic>? _events;
Stream<dynamic> get _eventStream => _events ??= _eventChannel.receiveBroadcastStream().asBroadcastStream();

void exitApp() {
  _channel.invokeMethod('exitApp');
}

/// 启动时读取一次的 Android SDK_INT；未知或非 Android 时为 0。
int androidSdkInt = 0;
Future<void> initAndroidSdkInt() async {
  final v = await _channel.invokeMethod<num>('getSdkInt');
  androidSdkInt = v?.toInt() ?? 0;
}

Future<List<String>> getSupportedAbis() async => ((await _channel.invokeMethod<List>('getSupportedAbis')) ?? []).cast<String>();

/// 通过 FileProvider 调起系统安装器安装 APK。
Future<void> installApk(String filePath, String fileProviderAuthority) =>
    _channel.invokeMethod('installApk', [filePath, fileProviderAuthority]);

/// 保持屏幕常亮；已开启时不重复调用原生。
void screenkeepAwake() {
  if (muselo.isScreenKeepAwake) return;
  muselo.isScreenKeepAwake = true;
  _channel.invokeMethod('screenkeepAwake');
}

/// 取消屏幕常亮。
void screenUnkeepAwake() {
  if (!muselo.isScreenKeepAwake) return;
  muselo.isScreenKeepAwake = false;
  _channel.invokeMethod('screenUnkeepAwake');
}

Future<String> getWIFIIPV4Address() async => (await _channel.invokeMethod<String>('getWIFIIPV4Address')) ?? '';

Future<String> getDeviceName() async {
  final n = await _channel.invokeMethod<String>('getDeviceName');
  return (n == null || n.isEmpty) ? 'Unknown' : n;
}

Future<bool> isNotificationsEnabled() async => (await _channel.invokeMethod<bool>('isNotificationsEnabled')) ?? true;

// 打开系统权限页，等用户返回应用（变为 active / resume）1 秒后用 [check] 复查结果。
// 原生调用未成功打开权限页时直接返回 false。Android 用原版 AppState 事件，其他平台用 Flutter 生命周期。
Future<bool> _requestPermission(String method, Future<bool> Function() check) {
  final completer = Completer<bool>();
  late final void Function() unsubscribe;
  var listening = true;
  void removeListener() {
    if (!listening) return;
    listening = false;
    unsubscribe();
  }

  void resolve(bool value) {
    if (!completer.isCompleted) completer.complete(value);
  }

  void onResume() {
    removeListener();
    Timer(const Duration(seconds: 1), () {
      unawaited(check().then(resolve));
    });
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    unsubscribe = nativeAppState.addChangeListener((state) {
      if (state == 'active') onResume();
    });
  } else {
    final listener = AppLifecycleListener(onResume: onResume);
    unsubscribe = listener.dispose;
  }
  unawaited(_channel.invokeMethod<bool>(method).then((result) {
    if (result == true) return;
    removeListener();
    resolve(false);
  }));
  return completer.future;
}

/// 引导用户开启通知权限，返回用户返回后的实际状态。
Future<bool> requestNotificationPermission() =>
    _requestPermission('openNotificationPermissionActivity', isNotificationsEnabled);

Future<void> shareText(String shareTitle, String title, String text) =>
    _channel.invokeMethod('shareText', [shareTitle, title, text]);

/// 通过系统分享面板把本机文件发送给其他应用 / 联系人。
Future<void> shareFiles(List<String> filePaths, {String mimeType = 'audio/*', String dialogTitle = ''}) =>
    _channel.invokeMethod('shareFiles', [dialogTitle, mimeType, filePaths]);

Future<String?> getSystemLocales() => _channel.invokeMethod<String>('getSystemLocales');

/// 监听屏幕亮灭等状态，返回取消函数。
void Function() onScreenStateChange(void Function(String state) handler) {
  final sub = _eventStream.listen((event) {
    if (event is Map && event['name'] == 'screen-state') handler(event['state'] as String);
  });
  return () => sub.cancel();
}

/// 窗口尺寸；[startup] 为 true 时取启动时记录的尺寸。
Future<({double width, double height})> getWindowSize({bool startup = false}) async {
  final r = await _channel.invokeMethod<Map>(startup ? 'getStartupWindowSize' : 'getWindowSize');
  return (width: ((r?['width'] as num?) ?? 0).toDouble(), height: ((r?['height'] as num?) ?? 0).toDouble());
}

/// 状态栏高度：与原版 RN StatusBar.currentHeight 一样取系统资源常量，与实际 insets 无关。
Future<double> getStatusBarHeight() async =>
    ((await _channel.invokeMethod<num>('getStatusBarHeight')) ?? 0).toDouble();

Future<bool> isIgnoringBatteryOptimization() async => (await _channel.invokeMethod<bool>('isIgnoringBatteryOptimization')) ?? true;

/// 引导用户把应用加入电池优化白名单，返回用户返回后的实际状态。
Future<bool> requestIgnoreBatteryOptimization() =>
    _requestPermission('requestIgnoreBatteryOptimization', isIgnoringBatteryOptimization);

/// 一次性读取窗口布局：屏幕尺寸、密度、字体缩放以及窗口框架尺寸。
Future<({({num width, num height, num density, num fontScale}) dimensions, ({double width, double height}) frame})> getWindowLayoutSnapshot() async {
  final r = (await _channel.invokeMethod<Map>('getWindowLayoutSnapshot'))!;
  return (dimensions:(width:r['width'] as num,height:r['height'] as num,density:r['density'] as num,fontScale:r['fontScale'] as num),
    frame:(width:(r['frameWidth'] as num).toDouble(),height:(r['frameHeight'] as num).toDouble()));
}
