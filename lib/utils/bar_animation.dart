import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'frame.dart';

/// The paired 200 ms native timings used by the original search/selection bars.
/// Visibility is independent from the animated values: an interrupted hide
/// still receives a truthy {finished: false} object in the original callback.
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

  bool get rendered => _visible || !_played;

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

  /// Replacing animated opacity with a literal zero detaches its value node.
  /// Wait for the committed state: false then true in one event does not detach.
  void setOpacityAttached(bool attached) => _nextOpacityAttached = attached;

  /// Apply Animated.View/AnimatedProps detach before sampling another frame.
  /// A replacement pair can start while a stopped hide is still being batched;
  /// only the final rendered state determines whether that pair is detached.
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
