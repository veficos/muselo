import 'dart:async';
import 'package:flutter/services.dart';
import '../legacy_undefined.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../legacy_string.dart' show legacyJsonNumber;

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

double _getAlpha(Object? n) => legacyJsonNumber(n) / 100;
double _getTextSize(Object? n) => legacyJsonNumber(n) / 10;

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

/// 发送歌词事件
Future<void> setSendLyricTextEvent(bool isSend) =>
    _call('setSendLyricTextEvent', [isSend]);

/// show lyric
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

/// hide lyric
Future<void> hideDesktopLyricView() => _call('hideDesktopLyric');

/// play lyric
Future<void> play(num time) => _call('play', [time]);

/// pause lyric
Future<void> pause() => _call('pause');

/// set lyric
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
Future<void> setAlpha(num alpha) => _call('setAlpha', [_getAlpha(alpha)]);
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

/// 原生端在未授权时会抛出异常（与原 Promise reject 一致）
Future<void> checkOverlayPermission() =>
    _channel.invokeMethod('checkOverlayPermission');
Future<void> openOverlayPermissionActivity() =>
    _call('openOverlayPermissionActivity');

void Function() onPositionChange(void Function(dynamic position) handler) =>
    _subscribe('set-position', handler);

void Function() onLyricLinePlay(void Function(dynamic lineInfo) handler) =>
    _subscribe('lyric-line-play', handler);
