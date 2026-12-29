import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'frame.dart';

/// 复刻原版搜索栏 / 多选栏的显隐动画：透明度与位移成对执行约 200ms 的原生缓动。
/// 可见性与动画值相互独立：被打断的隐藏动画在原版回调里也会收到一个为真值的 {finished: false}，
/// 所以隐藏一旦开始，结束时（无论是否被打断）都会把栏视为隐藏。
class LegacyBarAnimation extends ChangeNotifier {
  LegacyBarAnimation({required TickerProvider vsync, required this.hiddenY}) {
    _ticker = vsync.createTicker(_tick);
  }

  final double hiddenY;
  late final Ticker _ticker;
  bool _disposed = false, _visible = false, _played = true;
  bool _opacityAttached = true, _nextOpacityAttached = true;
  bool? _hiding;
  Duration? _firstFrame;
  double opacity = 0, translateY = 0;
  double _fromOpacity = 0, _fromY = 0;

  /// 栏是否需要渲染：可见，或者动画尚未播放完。
  bool get rendered => _visible || !_played;

  // 原版缓动曲线按 60fps 采样的 13 帧进度（约 200ms）。
  static const _frames = [
    0.0,
    0.022249135687575597,
    0.07808196049642172,
    0.15767840628626967,
    0.2558254986449122,
    0.36982983491413485,
    0.5,
    0.6301701650858652,
    0.7441745013550877,
    0.8423215937137303,
    0.9219180395035783,
    0.9777508643124244,
    1.0,
  ];

  /// 显示：先挂上栏，等宿主提交一帧后再从 [hiddenY] 播放入场动画。
  void show() {
    _visible = true;
    _played = false;
    notifyListeners();
    requestAnimationFrame(() {
      if (_disposed) return;
      _finish();
      translateY = hiddenY;
      _start(hiding: false);
      notifyListeners();
    }, afterHostCommit: true);
  }

  /// 隐藏：从当前值播放离场动画，结束后栏不再渲染。
  void hide() {
    _played = false;
    _finish();
    _start(hiding: true);
    notifyListeners();
  }

  void _start({required bool hiding}) {
    _hiding = hiding;
    _firstFrame = null;
    _ticker.start();
  }

  /// 记录透明度是否仍绑定动画值。原版把动画透明度换成字面量 0 会解除绑定；
  /// 这里只记下待提交的状态，同一事件里先 false 后 true 不算解除。
  void setOpacityAttached(bool attached) => _nextOpacityAttached = attached;

  /// 在采样下一帧之前应用原版 Animated.View 的解绑语义：栏不再渲染或透明度解除绑定时，立即结束当前动画。
  /// 已停止的隐藏动画尚在批处理时可能又开始新的一对动画，只有最终提交的状态决定它们是否被解绑。
  void commitView() {
    if (!rendered || (_opacityAttached && !_nextOpacityAttached)) _finish();
    _opacityAttached = _nextOpacityAttached;
  }

  void _finish() {
    final hiding = _hiding;
    if (hiding == null) return;
    _hiding = null;
    _ticker.stop();
    if (hiding) _visible = false;
    _played = true;
  }

  void _tick(Duration elapsed) {
    commitView();
    if (_hiding == null) {
      notifyListeners();
      return;
    }
    if (_firstFrame == null) {
      _firstFrame = elapsed;
      _fromOpacity = opacity;
      _fromY = translateY;
    }
    final millis = (elapsed - _firstFrame!).inMilliseconds;
    // 按 60fps 把经过时间换算成帧序号。
    final index = (millis / (1000 / 60)).round();
    final toOpacity = _hiding! ? 0.0 : 0.92;
    final toY = _hiding! ? hiddenY : 0.0;
    if (index >= _frames.length - 1) {
      opacity = toOpacity;
      translateY = toY;
      _finish();
    } else {
      opacity = _fromOpacity + _frames[index] * (toOpacity - _fromOpacity);
      translateY = _fromY + _frames[index] * (toY - _fromY);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker.dispose();
    super.dispose();
  }
}
