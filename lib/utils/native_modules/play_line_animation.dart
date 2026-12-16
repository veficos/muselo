import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/animation.dart';

import 'play_line_easing.dart';

final _scope = Object();
final _defaultRuntime = PlayLineAnimationRuntime();

R runWithPlayLineAnimations<R>(
  PlayLineAnimationRuntime runtime,
  R Function() body,
) => runZoned(body, zoneValues: {_scope: runtime});

/// Per-engine bridge. Native end messages, rather than Flutter ticker futures,
/// own normal completion. Cancellation still invokes the old callback inline.
class PlayLineAnimationRuntime {
  PlayLineAnimationRuntime({BinaryMessenger? messenger, this.onError})
    : _channel = MethodChannel(
        'com.muselo.app/playLineAnimation',
        const StandardMethodCodec(),
        messenger,
      ),
      _zone = Zone.current {
    _channel.setMethodCallHandler(_receive);
  }

  static PlayLineAnimationRuntime? get current =>
      Zone.current[_scope] as PlayLineAnimationRuntime? ??
      (Platform.isAndroid ? _defaultRuntime : null);

  final MethodChannel _channel;
  final Zone _zone;
  final void Function(Object, StackTrace)? onError;
  final _owners = <int, PlayLineOpacity>{};
  int _nextOwner = 0;

  int _register(PlayLineOpacity owner) {
    final id = ++_nextOwner;
    _owners[id] = owner;
    return id;
  }

  void _report(Object error, StackTrace stack) {
    if (onError != null) {
      onError!(error, stack);
    } else {
      _zone.handleUncaughtError(error, stack);
    }
  }

  void _send(String method, List<Object?> args) {
    unawaited(_channel.invokeMethod<void>(method, args).catchError(_report));
  }

  Future<void> _receive(MethodCall call) async {
    final args = call.arguments as List;
    final owner = _owners[(args[0] as num).toInt()];
    if (owner == null) return;
    try {
      _zone.run(
        () => runWithPlayLineAnimations(this, () {
          final epoch = (args[1] as num).toInt();
          switch (call.method) {
            case 'value':
              owner._nativeValue(epoch, (args[2] as num).toDouble());
            case 'snapshot':
              owner._nativeSnapshot(epoch, (args[2] as num).toDouble());
            case 'end':
              owner._nativeEnd(
                epoch,
                (args[2] as num).toInt(),
                args[3] as bool,
                (args[4] as num).toDouble(),
              );
            default:
              throw MissingPluginException(call.method);
          }
        }),
      );
    } catch (error, stack) {
      _report(error, stack);
    }
  }
}

class PlayLineOpacity extends Animation<double> with ChangeNotifier {
  PlayLineOpacity({required TickerProvider vsync, double initialValue = 0})
    : _runtime = PlayLineAnimationRuntime.current {
    _value = initialValue;
    _retainedValue = initialValue;
    _owner = _runtime?._register(this) ?? 0;
    if (_runtime == null) _portableTicker = vsync.createTicker(_portableFrame);
  }

  final PlayLineAnimationRuntime? _runtime;
  late final int _owner;
  Ticker? _portableTicker;
  final _endCallbacks = <int, void Function(bool)>{};
  final _statusListeners = <AnimationStatusListener>[];
  List<double> _frames = playLineNativeFrames(300);
  int _epoch = 0, _nextAnimation = 0;
  int? _active;
  bool _node = false, _disposed = false;
  double _value = 0, _retainedValue = 0, _portableFrom = 0, _target = 0;
  AnimationStatus _status = AnimationStatus.dismissed;

  @override
  double get value => _value;

  /// Android PlatformView bindings identify the same graph as native messages.
  int get nativeOwner => _owner;
  int get nativeEpoch => _epoch;
  @override
  AnimationStatus get status => _status;
  @override
  void addStatusListener(AnimationStatusListener listener) =>
      _statusListeners.add(listener);
  @override
  void removeStatusListener(AnimationStatusListener listener) =>
      _statusListeners.remove(listener);

  void _setStatus(AnimationStatus next) {
    if (_status == next) return;
    _status = next;
    for (final listener in List<AnimationStatusListener>.of(_statusListeners)) {
      listener(next);
    }
  }

  void _setValue(double next) {
    if (_disposed || next == _value) return;
    _value = next;
    notifyListeners();
  }

  void attach() {
    if (_disposed || _node) return;
    _node = true;
    _epoch++;
    _setValue(_retainedValue);
    _runtime?._send('attach', [_owner, _epoch, _retainedValue]);
  }

  void _cancel({bool sendStop = true}) {
    final id = _active;
    if (id == null) return;
    _active = null;
    _portableTicker?.stop();
    if (sendStop) _runtime?._send('stop', [_owner, _epoch, id]);
    _endCallbacks.remove(id)?.call(false);
  }

  void start(bool visible, void Function(bool finished) onEnd) =>
      animateTo(visible ? 1 : 0, playLineNativeFrames(300), onEnd);

  /// Shared RN frame driver, also used by the native PlayLine touchable child.
  void animateTo(
    double target,
    List<double> frames,
    void Function(bool finished) onEnd,
  ) {
    if (_disposed) return;
    _cancel();
    if (_disposed) return;
    attach();
    final id = ++_nextAnimation;
    _endCallbacks[id] = onEnd;
    _active = id;
    _target = target;
    _frames = frames;
    _setStatus(target == 1 ? AnimationStatus.forward : AnimationStatus.reverse);
    if (_runtime != null) {
      _runtime._send('start', [_owner, _epoch, id, _target, _frames]);
    } else {
      _portableFrom = _value;
      _portableTicker!.start();
    }
  }

  void detach() {
    if (_disposed || !_node) return;
    _cancel(sendStop: false);
    if (_runtime != null) {
      _runtime._send('detach', [_owner, _epoch]);
    } else {
      _retainedValue = _value;
    }
    _node = false;
  }

  void _nativeValue(int epoch, double next) {
    if (!_node || epoch != _epoch) return;
    _setValue(next);
  }

  void _nativeSnapshot(int epoch, double next) {
    if (epoch > _epoch) throw StateError('Unknown animation epoch');
    _retainedValue = next;
  }

  void _nativeEnd(int epoch, int id, bool finished, double next) {
    _nativeSnapshot(epoch, next);
    final callback = _endCallbacks.remove(id);
    if (callback == null) return;
    if (_active == id) {
      _active = null;
      if (finished)
        _setStatus(
          _target == 1 ? AnimationStatus.completed : AnimationStatus.dismissed,
        );
    }
    callback(finished);
  }

  void _portableFrame(Duration elapsed) {
    final id = _active;
    if (id == null) return;
    final index = (elapsed.inMilliseconds / (1000 / 60)).round();
    final done = index >= _frames.length - 1;
    _setValue(
      done
          ? _target
          : _portableFrom + _frames[index] * (_target - _portableFrom),
    );
    if (done) {
      _portableTicker!.stop();
      _nativeEnd(_epoch, id, true, _value);
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _endCallbacks.clear();
    _active = null;
    _runtime?._send('release', [_owner]);
    _runtime?._owners.remove(_owner);
    _portableTicker?.dispose();
    _statusListeners.clear();
    super.dispose();
  }
}
