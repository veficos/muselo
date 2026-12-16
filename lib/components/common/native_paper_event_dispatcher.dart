import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:jni/jni.dart';

import '../../event/microtasks.dart';
import '../../utils/view_measurement.dart';
import 'paper_event_dispatcher.dart';
import 'native_scroll_events.dart';

final _nativeClass = JClass.forName(
  'com/muselo/app/flutter/NativeScrollChannel',
);
final _dispatch = _nativeClass.staticMethodId(
  'dispatch',
  '(JILjava/lang/String;JIZ[B)V',
);
final _dispatchScroll = _nativeClass.staticMethodId(
  'dispatchScroll',
  '(JILjava/lang/String;JIZ[B)V',
);
final _setDensity = _nativeClass.staticMethodId('setDensity', '(JJD)V');
final _createView = _nativeClass.staticMethodId('createView', '(JJJZ)V');
final _createClippingNode = _nativeClass.staticMethodId(
  'createClippingNode',
  '(JJIIJJ)V',
);
final _enqueueScrollCommand = _nativeClass.staticMethodId(
  'enqueueScrollCommand',
  '(JIJJ[B)V',
);
final _enqueueScrollInput = _nativeClass.staticMethodId(
  'enqueueScrollInput',
  '(JIJ[B)V',
);
final _scrollViewSnapshot = _nativeClass.staticMethodId(
  'scrollViewSnapshot',
  '(JIJ)[B',
);
final _submitViewBatch = _nativeClass.staticMethodId(
  'submitViewBatch',
  '(J[B)V',
);
final _runJs = _nativeClass.staticMethodId('runJs', '(JJ)[[B');
final _hasWork = _nativeClass.staticMethodId('hasWork', '(J)Z');
final _registerScrollState = _nativeClass.staticMethodId(
  'registerScrollState',
  '(JI)V',
);
final _unregisterScrollState = _nativeClass.staticMethodId(
  'unregisterScrollState',
  '(JI)V',
);
final _scrollInput = _nativeClass.staticMethodId('scrollInput', '(JI[B)[B');

/// Native UI/lifecycle ownership with synchronous JNI event and batch transfer.
class NativePaperEventDispatcher
    with WidgetsBindingObserver
    implements PaperEventQueue {
  NativePaperEventDispatcher({
    this.onEvent,
    this.onScrollState,
    MethodChannel channel = const MethodChannel(
      'com.muselo.app/scrollDispatcher',
    ),
  }) : _channel = channel;

  final MethodChannel _channel;
  void Function(PaperEvent)? onEvent;
  void Function(Map<String, dynamic>)? onScrollState;
  static final _scopes = Expando<NativePaperEventDispatcher>();
  static Object get _scope => eventRuntimeScope ?? GestureBinding.instance;
  static NativePaperEventDispatcher? get currentForScope => _scopes[_scope];

  static Future<void> initializeForCurrentScope() {
    final queue = _scopes[_scope] ??= NativePaperEventDispatcher();
    return queue.initialize();
  }

  static const _codec = StandardMessageCodec();
  final _pending = <(String, Map<dynamic, dynamic>)>[];
  final _viewCallbacks = <int, MeasurementCallback>{};
  final _viewOperations = <List<Object?>>[];
  int _nextViewTag = 1, _nextViewCallback = 1;
  int _nextClippingTag = 1;
  bool _viewBatchScheduled = false, _closed = false;
  Future<void>? _initializing;
  int? _engine;
  @override
  final listeners = <void Function(PaperEvent)>[];
  @override
  final batchListeners = <void Function()>[];

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'dispatch' &&
          call.method != 'measure' &&
          call.method != 'scrollState') {
        throw MissingPluginException(call.method);
      }
      final message = call.arguments as Map;
      if (_engine == null) {
        _pending.add((call.method, message));
      } else {
        _receiveMessage(call.method, message);
      }
    });
    _engine = (await _channel.invokeMethod<int>('open'))!;
    WidgetsBinding.instance.addObserver(this);
    didChangeMetrics();
    final pending = List.of(_pending);
    _pending.clear();
    for (final message in pending) {
      _receiveMessage(message.$1, message.$2);
    }
  }

  @override
  void didChangeMetrics() {
    if (_engine == null || _closed) return;
    for (final view in WidgetsBinding.instance.platformDispatcher.views) {
      _setDensity.call(_nativeClass, jvoid.type, [
        _handle,
        view.viewId,
        view.devicePixelRatio,
      ]);
    }
  }

  int createView(int view, bool rooted) {
    final tag = _nextViewTag++;
    _createView.call(_nativeClass, jvoid.type, [_handle, tag, view, rooted]);
    _scheduleViewBatch();
    return tag;
  }

  int createClippingNode(
    int kind, {
    int target = 0,
    int generation = 1,
    int view = 0,
  }) {
    final tag = _nextClippingTag++;
    _createClippingNode.call(_nativeClass, jvoid.type, [
      _handle,
      tag,
      JValueInt(kind),
      JValueInt(target),
      generation,
      view,
    ]);
    _scheduleViewBatch();
    return tag;
  }

  /// Own the complete operation before the later microtask encodes its batch.
  void enqueueClippingOperation(List<Object?> operation) {
    final encoded = _codec.encodeMessage(operation)!;
    final copy = (_codec.decodeMessage(encoded) as List).cast<Object?>();
    _viewOperations.add(copy);
    _scheduleViewBatch();
  }

  void enqueueScrollCommand(
    int target,
    int generation,
    int requestId,
    Object command,
    List<Object?> args,
  ) {
    final encoded = _codec.encodeMessage([command, args])!;
    using((arena) {
      final bytes = JByteArray.from(
        encoded.buffer.asUint8List(
          encoded.offsetInBytes,
          encoded.lengthInBytes,
        ),
      )..releasedBy(arena);
      _enqueueScrollCommand.call(_nativeClass, jvoid.type, [
        _handle,
        JValueInt(target),
        generation,
        requestId,
        bytes,
      ]);
    });
    _scheduleViewBatch();
  }

  Map<String, dynamic>? readScrollViewState(int target, int generation) =>
      using((arena) {
        final bytes = _scrollViewSnapshot.call(_nativeClass, JByteArray.type, [
          _handle,
          JValueInt(target),
          generation,
        ])..releasedBy(arena);
        final value = _decode(bytes);
        return value == null ? null : Map<String, dynamic>.from(value as Map);
      });

  /// Real input is owned by the native UI task before it updates the shared
  /// scroll instance. Presentation acknowledgments never enter this method.
  void enqueueScrollInput(
    int target,
    int generation,
    NativeScrollEvents state,
    NativeScrollEventType? type,
    double velocityX,
    double velocityY, {
    bool notifySameOffset = true,
    int inputSequence = 0,
    bool updatePosition = true,
  }) {
    if (_closed) return;
    final encoded = _codec.encodeMessage([
      type?.eventName,
      state.x,
      state.y,
      velocityX,
      velocityY,
      notifySameOffset,
      inputSequence,
      updatePosition,
    ])!;
    using((arena) {
      final bytes = JByteArray.from(
        encoded.buffer.asUint8List(
          encoded.offsetInBytes,
          encoded.lengthInBytes,
        ),
      )..releasedBy(arena);
      _enqueueScrollInput.call(_nativeClass, jvoid.type, [
        _handle,
        JValueInt(target),
        generation,
        bytes,
      ]);
    });
  }

  void registerScrollState(int target) => _registerScrollState.call(
    _nativeClass,
    jvoid.type,
    [_handle, JValueInt(target)],
  );

  void unregisterScrollState(int target) {
    if (_closed) return;
    _unregisterScrollState.call(_nativeClass, jvoid.type, [
      _handle,
      JValueInt(target),
    ]);
  }

  void scrollInput(
    NativeScrollEvents state,
    NativeScrollEventType? type,
    double velocityX,
    double velocityY,
  ) {
    final encoded = _codec.encodeMessage({
      'pixels': [
        state.x,
        state.y,
        state.contentWidth,
        state.contentHeight,
        state.width,
        state.height,
      ],
      'view': state.viewId,
      'density': state.density,
      'throttle': state.throttle,
      'content': state.hasContent,
      'dispatcher': state.hasDispatcher,
      'name': type?.eventName,
      'vx': velocityX,
      'vy': velocityY,
    })!;
    final result = using((arena) {
      final input = JByteArray.from(
        encoded.buffer.asUint8List(
          encoded.offsetInBytes,
          encoded.lengthInBytes,
        ),
      )..releasedBy(arena);
      final output = _scrollInput.call(_nativeClass, JByteArray.type, [
        _handle,
        JValueInt(state.target),
        input,
      ])..releasedBy(arena);
      return _decode(output) as Map;
    });
    state.dispatchState.velocityX = (result['vx'] as num).toDouble();
    state.dispatchState.velocityY = (result['vy'] as num).toDouble();
    state.lastDispatch = result['lastDispatch'] as int;
    final listener = result['listener'] as List?;
    if (listener != null) {
      state.onListener?.call(
        NativeScrollEventType.values.firstWhere(
          (v) => v.eventName == listener[0],
        ),
        (listener[1] as num).toDouble(),
        (listener[2] as num).toDouble(),
      );
    }
    final envelope = result['event'] as Map?;
    if (envelope != null) {
      final event = PaperEvent(
        target: envelope['target'] as int,
        name: envelope['name'] as String,
        timestamp: envelope['timestamp'] as int,
        canCoalesce: envelope['coalesce'] as bool,
        data: Map<String, dynamic>.from(envelope['data'] as Map),
      );
      for (final listener in [...listeners]) {
        listener(event);
      }
      event.dispose();
    }
  }

  void updateView(int tag, int view, List<int>? pixels) {
    _viewOperations.add(pixels == null ? [2, tag] : [1, tag, view, ...pixels]);
    _scheduleViewBatch();
  }

  void updateDynamicViewTransforms(
    int tag,
    int view,
    List<Object?> transforms,
    int clipTag,
  ) {
    enqueueClippingOperation([6, tag, view, ...transforms, clipTag]);
  }

  void measureView(int tag, MeasurementCallback callback) {
    final id = _nextViewCallback++;
    _viewCallbacks[id] = callback;
    _viewOperations.add([3, tag, id]);
    _scheduleViewBatch();
  }

  void _scheduleViewBatch() {
    if (_viewBatchScheduled || _closed) return;
    _viewBatchScheduled = true;
    scheduleMicrotask(() {
      _viewBatchScheduled = false;
      if (_closed) return;
      final operations = List.of(_viewOperations);
      _viewOperations.clear();
      final encoded = _codec.encodeMessage(operations)!;
      using((arena) {
        final bytes = JByteArray.from(
          encoded.buffer.asUint8List(
            encoded.offsetInBytes,
            encoded.lengthInBytes,
          ),
        )..releasedBy(arena);
        _submitViewBatch.call(_nativeClass, jvoid.type, [_handle, bytes]);
      });
    });
  }

  void _receiveMessage(String method, Map<dynamic, dynamic> message) {
    if (_closed || message['engine'] != _handle) return;
    if (method == 'dispatch') {
      _receive(message);
      return;
    }
    if (method == 'scrollState') {
      try {
        onScrollState?.call(Map<String, dynamic>.from(message));
      } catch (error, stack) {
        reportEventError(error, stack);
      }
      return;
    }
    try {
      final callback = _viewCallbacks.remove(message['callback']);
      if (callback == null)
        throw StateError('Unknown native measurement callback');
      final values = (message['result'] as List).cast<num>();
      callback(
        values.isEmpty
            ? const ViewMeasurement.missing()
            : ViewMeasurement(
                values[2].toDouble(),
                values[3].toDouble(),
                values[4].toDouble(),
                values[5].toDouble(),
              ),
      );
    } catch (error, stack) {
      reportEventError(error, stack);
    }
  }

  int get _handle =>
      _engine ?? (throw StateError('Native scroll queue is not initialized'));

  void _receive(Map<dynamic, dynamic> message) {
    if (message['engine'] != _handle) return;
    try {
      using((arena) {
        final batch = _runJs.call(_nativeClass, JArray.type(JByteArray.type), [
          _handle,
          message['task'] as int,
        ])..releasedBy(arena);
        for (final bytes in batch) {
          bytes.releasedBy(arena);
          final envelope = _decode(bytes) as Map;
          final event = PaperEvent(
            target: envelope['target'] as int,
            name: envelope['name'] as String,
            timestamp: envelope['timestamp'] as int,
            coalescingKey: envelope['key'] as int,
            canCoalesce: envelope['coalesce'] as bool,
            data: Map<String, dynamic>.from(envelope['data'] as Map),
          );
          onEvent?.call(event);
          event.dispose();
        }
      });
      for (final listener in [...batchListeners]) {
        listener();
      }
    } catch (error, stack) {
      reportEventError(error, stack);
    }
  }

  static Object? _decode(JByteArray bytes) {
    final copy = Uint8List.fromList(bytes.getRange(0, bytes.length));
    return _codec.decodeMessage(ByteData.sublistView(copy));
  }

  @override
  void dispatch(PaperEvent event) {
    if (!event.initialized)
      throw StateError("Dispatched event hasn't been initialized");
    final handle = _handle;
    for (final listener in [...listeners]) {
      listener(event);
    }
    final data = _codec.encodeMessage({
      'target': event.target,
      'name': event.name,
      'timestamp': event.timestamp,
      'key': event.coalescingKey.toSigned(16),
      'coalesce': event.canCoalesce,
      'data': event.data,
      if (event.nativeScroll != null) 'scroll': event.nativeScroll,
    })!;
    using((arena) {
      final name = event.name.toJString()..releasedBy(arena);
      final payload = JByteArray.from(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      )..releasedBy(arena);
      (event.nativeScroll == null ? _dispatch : _dispatchScroll)
          .call(_nativeClass, jvoid.type, [
            handle,
            JValueInt(event.target),
            name,
            event.timestamp,
            JValueInt(event.coalescingKey),
            event.canCoalesce,
            payload,
          ]);
    });
  }

  @override
  bool get hasWork => _hasWork.call(_nativeClass, jboolean.type, [_handle]);
}
