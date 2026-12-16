import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

import '../../config/global_data.dart';
import 'app_state.dart';

const _channel = MethodChannel('com.muselo.app/utils');
const _eventChannel = EventChannel('com.muselo.app/utils_event');

Future<String> formatLogTime(int milliseconds) async =>
    (await _channel.invokeMethod<String>('formatLogTime', [milliseconds]))!;

Stream<dynamic>? _events;
Stream<dynamic> get _eventStream => _events ??= _eventChannel.receiveBroadcastStream().asBroadcastStream();

void exitApp() {
  _channel.invokeMethod('exitApp');
}

/// Android SDK_INT read once at startup (0 when unknown / not Android).
int androidSdkInt = 0;
Future<void> initAndroidSdkInt() async {
  final v = await _channel.invokeMethod<num>('getSdkInt');
  androidSdkInt = v?.toInt() ?? 0;
}

Future<List<String>> getSupportedAbis() async => ((await _channel.invokeMethod<List>('getSupportedAbis')) ?? []).cast<String>();

Future<void> installApk(String filePath, String fileProviderAuthority) =>
    _channel.invokeMethod('installApk', [filePath, fileProviderAuthority]);

void screenkeepAwake() {
  if (muselo.isScreenKeepAwake) return;
  muselo.isScreenKeepAwake = true;
  _channel.invokeMethod('screenkeepAwake');
}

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

Future<bool> requestNotificationPermission() =>
    _requestPermission('openNotificationPermissionActivity', isNotificationsEnabled);

Future<void> shareText(String shareTitle, String title, String text) =>
    _channel.invokeMethod('shareText', [shareTitle, title, text]);

/// 通过系统分享面板把本机文件发送给其他应用/联系人。
Future<void> shareFiles(List<String> filePaths, {String mimeType = 'audio/*', String dialogTitle = ''}) =>
    _channel.invokeMethod('shareFiles', [dialogTitle, mimeType, filePaths]);

Future<String?> getSystemLocales() => _channel.invokeMethod<String>('getSystemLocales');

void Function() onScreenStateChange(void Function(String state) handler) {
  final sub = _eventStream.listen((event) {
    if (event is Map && event['name'] == 'screen-state') handler(event['state'] as String);
  });
  return () => sub.cancel();
}

Future<({double width, double height})> getWindowSize({bool startup = false}) async {
  final r = await _channel.invokeMethod<Map>(startup ? 'getStartupWindowSize' : 'getWindowSize');
  return (width: ((r?['width'] as num?) ?? 0).toDouble(), height: ((r?['height'] as num?) ?? 0).toDouble());
}

/// RN StatusBar.currentHeight is a resource constant, independent of insets.
Future<double> getStatusBarHeight() async =>
    ((await _channel.invokeMethod<num>('getStatusBarHeight')) ?? 0).toDouble();

Future<bool> isIgnoringBatteryOptimization() async => (await _channel.invokeMethod<bool>('isIgnoringBatteryOptimization')) ?? true;

Future<bool> requestIgnoreBatteryOptimization() =>
    _requestPermission('requestIgnoreBatteryOptimization', isIgnoringBatteryOptimization);

Future<({({num width, num height, num density, num fontScale}) dimensions, ({double width, double height}) frame})> getWindowLayoutSnapshot() async {
  final r = (await _channel.invokeMethod<Map>('getWindowLayoutSnapshot'))!;
  return (dimensions:(width:r['width'] as num,height:r['height'] as num,density:r['density'] as num,fontScale:r['fontScale'] as num),
    frame:(width:(r['frameWidth'] as num).toDouble(),height:(r['frameHeight'] as num).toDouble()));
}
