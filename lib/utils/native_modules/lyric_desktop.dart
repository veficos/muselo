import 'dart:async';
import 'package:flutter/services.dart';
import '../legacy_undefined.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../legacy_string.dart' show legacyJsonNumber;

// Android 桌面歌词（悬浮窗）原生模块的通道封装。

const _channel = MethodChannel('com.muselo.app/lyricDesktop');
const _eventChannel = EventChannel('com.muselo.app/lyricDesktop_event');
Stream<dynamic>? _events;
StreamSubscription<dynamic>? _subscription;
final _listeners = <String, List<void Function(dynamic)>>{};

void _dispatch(dynamic event) {
  if (event is! Map) return;
  final listeners = _listeners[event['name']];
  if (listeners == null) return;
  for (final listener in List<void Function(dynamic)>.of(listeners)) {
    listener(event['payload']);
  }
}

// 订阅原生事件；首个监听者注册时才连接事件流，最后一个移除时断开。返回的取消函数可重复调用。
void Function() _subscribe(String name, void Function(dynamic) handler) {
  void registration(dynamic payload) => handler(payload);
  (_listeners[name] ??= []).add(registration);
  _subscription ??= (_events ??= _eventChannel.receiveBroadcastStream()).listen(
    _dispatch,
  );
  var removed = false;
  return () {
    if (removed) return;
    removed = true;
    final listeners = _listeners[name]!;
    listeners.remove(registration);
    if (listeners.isEmpty) _listeners.remove(name);
    if (_listeners.isEmpty) {
      final subscription = _subscription;
      _subscription = null;
      unawaited(subscription?.cancel());
    }
  };
}

// 设置值 → 原生参数：透明度为百分比（0–100 → 0–1），字号放大了 10 倍保存。
double _getAlpha(Object? n) => legacyJsonNumber(n) / 100;
double _getTextSize(Object? n) => legacyJsonNumber(n) / 10;

// MethodChannel 无法传 undefined：列表中转为 null，Map 中直接去掉该键。
dynamic _bridgeValue(dynamic value) {
  if (value is LegacyUndefined) return null;
  if (value is List) return value.map(_bridgeValue).toList();
  if (value is Map) {
    return {
      for (final entry in value.entries)
        if (entry.value is! LegacyUndefined)
          entry.key: _bridgeValue(entry.value),
    };
  }
  return value;
}

Future<void> _call(String method, [dynamic args]) async {
  await _channel.invokeMethod(method, _bridgeValue(args));
}

/// 是否让原生端回传当前歌词行事件（见 [onLyricLinePlay]）。
Future<void> setSendLyricTextEvent(bool isSend) =>
    _call('setSendLyricTextEvent', [isSend]);

/// 显示桌面歌词悬浮窗并应用全部样式设置；[opacity] 为百分比，[textSize] 为放大 10 倍的字号。
Future<void> showDesktopLyricView({
  required Object? isShowToggleAnima,
  required Object? isSingleLine,
  required Object? width,
  required Object? maxLineNum,
  required Object? isLock,
  required Object? unplayColor,
  required Object? playedColor,
  required Object? shadowColor,
  required Object? opacity,
  required Object? textSize,
  required Object? positionX,
  required Object? positionY,
  required Object? textPositionX,
  required Object? textPositionY,
}) => _call('showDesktopLyric', [
  {
    'isSingleLine': isSingleLine,
    'isShowToggleAnima': isShowToggleAnima,
    'isLock': isLock,
    'unplayColor': unplayColor,
    'playedColor': playedColor,
    'shadowColor': shadowColor,
    'alpha': _getAlpha(opacity),
    'textSize': _getTextSize(textSize),
    'lyricViewX': positionX,
    'lyricViewY': positionY,
    'textX': (textPositionX as String).toUpperCase(),
    'textY': (textPositionY as String).toUpperCase(),
    'width': width,
    'maxLineNum': maxLineNum,
  },
]);

/// 隐藏桌面歌词。
Future<void> hideDesktopLyricView() => _call('hideDesktopLyric');

/// 从 [time]（毫秒）开始播放歌词。
Future<void> play(num time) => _call('play', [time]);

/// 暂停歌词滚动。
Future<void> pause() => _call('pause');

/// 设置歌词、翻译与罗马音；后两者为假值时传空串。
Future<void> setLyric(dynamic lyric, dynamic translation, dynamic romalrc) =>
    _call('setLyric', [
      lyric,
      legacyTruthy(translation) ? translation : '',
      legacyTruthy(romalrc) ? romalrc : '',
    ]);

Future<void> setPlaybackRate(dynamic rate) => _call('setPlaybackRate', [rate]);
Future<void> toggleTranslation(dynamic isShowTranslation) =>
    _call('toggleTranslation', [isShowTranslation]);
Future<void> toggleRoma(dynamic isShowRoma) =>
    _call('toggleRoma', [isShowRoma]);
Future<void> toggleLock(bool isLock) => _call('toggleLock', [isLock]);
Future<void> setColor(
  String? unplayColor,
  String? playedColor,
  String? shadowColor,
) => _call('setColor', [unplayColor, playedColor, shadowColor]);
/// 设置透明度（百分比）。
Future<void> setAlpha(num alpha) => _call('setAlpha', [_getAlpha(alpha)]);
/// 设置字号（放大 10 倍的值）。
Future<void> setTextSize(num size) =>
    _call('setTextSize', [_getTextSize(size)]);
Future<void> setShowToggleAnima(bool isShowToggleAnima) =>
    _call('setShowToggleAnima', [isShowToggleAnima]);
Future<void> setSingleLine(bool isSingleLine) =>
    _call('setSingleLine', [isSingleLine]);
Future<void> setMaxLineNum(num maxLineNum) =>
    _call('setMaxLineNum', [maxLineNum]);
Future<void> setWidth(num width) => _call('setWidth', [width]);
Future<void> setLyricTextPosition(String textX, String textY) =>
    _call('setLyricTextPosition', [textX.toUpperCase(), textY.toUpperCase()]);

/// 检查悬浮窗权限；未授权时原生端抛异常（与原版 Promise reject 一致）。
Future<void> checkOverlayPermission() =>
    _channel.invokeMethod('checkOverlayPermission');
Future<void> openOverlayPermissionActivity() =>
    _call('openOverlayPermissionActivity');

/// 用户拖动悬浮窗后的新位置。
void Function() onPositionChange(void Function(dynamic position) handler) =>
    _subscribe('set-position', handler);

/// 当前播放的歌词行（需先 setSendLyricTextEvent(true)）。
void Function() onLyricLinePlay(void Function(dynamic lineInfo) handler) =>
    _subscribe('lyric-line-play', handler);
