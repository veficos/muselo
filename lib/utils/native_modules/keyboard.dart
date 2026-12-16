import 'dart:async';
import 'dart:ui' show FlutterView;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding, WidgetsBindingObserver;

/// Android emits keyboard transitions independently of overlapping inset height.
/// Like RN Keyboard's emitter this service does not replay state to new listeners.
class NativeKeyboard {
  NativeKeyboard({
    MethodChannel channel = const MethodChannel(
      'com.muselo.app/keyboard',
    ),
  }) : _channel = channel;

  final MethodChannel _channel;
  final _listeners = <void Function(bool shown, double height)>[];
  bool _initialized = false;
  // ignore: unused_field
  _InsetKeyboardObserver? _insetObserver;

  void _dispatch(bool shown, double height) {
    for (final registration in List<void Function(bool, double)>.of(_listeners)) {
      registration(shown, height);
    }
  }

  void Function() addListener(
    void Function(bool shown, double height) listener,
  ) {
    if (!_initialized) {
      _initialized = true;
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        _insetObserver = _InsetKeyboardObserver(_dispatch)..start();
      }
      final buffers = ServicesBinding.instance.channelBuffers;
      buffers.resize(_channel.name, 0);
      buffers.resize(_channel.name, ChannelBuffers.kDefaultBufferSize);
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'keyboardDidShow' &&
            call.method != 'keyboardDidHide') {
          return;
        }
        final shown = call.method == 'keyboardDidShow';
        final height = shown
            ? ((call.arguments as Map)['height'] as num).toDouble()
            : 0.0;
        _dispatch(shown, height);
      });
    }
    void registration(bool shown, double height) => listener(shown, height);
    _listeners.add(registration);
    return () => _listeners.remove(registration);
  }
}

final nativeKeyboard = NativeKeyboard();

/// iOS：键盘高度 = 底部 viewInsets − 底部安全区（与 Android 的 imeBottom − barsBottom 一致），
/// 单位是逻辑像素。键盘一出现就发 keyboardDidShow（底部胶囊立刻让开）；iOS 的键盘动画会逐帧
/// 改 viewInsets，之后的高度变化合并成 120ms 后的一次更新；高度回到 0 时发 keyboardDidHide。
class _InsetKeyboardObserver with WidgetsBindingObserver {
  _InsetKeyboardObserver(this._emit);
  final void Function(bool shown, double height) _emit;
  bool _shown = false;
  double _height = 0;
  Timer? _settle;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  FlutterView? get _view {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    return views.isEmpty ? null : views.first;
  }

  double _currentHeight() {
    final view = _view;
    if (view == null) return 0;
    final h = (view.viewInsets.bottom - view.viewPadding.bottom) / view.devicePixelRatio;
    return h > 1 ? h : 0;
  }

  @override
  void didChangeMetrics() => _check();

  void _check() {
    final h = _currentHeight();
    if (h == 0) {
      _settle?.cancel();
      if (_shown) {
        _shown = false;
        _height = 0;
        _emit(false, 0);
      }
      return;
    }
    if (!_shown) {
      _shown = true;
      _height = h;
      _emit(true, h);
      return;
    }
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 120), () {
      final settled = _currentHeight();
      if (settled > 0 && (settled - _height).abs() >= 1) {
        _height = settled;
        _emit(true, settled);
      }
    });
  }
}
