import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../event/microtasks.dart';
import '../../utils/native_uptime.dart';
import 'native_paper_event_dispatcher.dart';
import 'native_scroll_events.dart';
import 'native_scroll_binding.dart';
import 'paper_event_dispatcher.dart';

/// All lists in the application's event scope share native uptime, event
/// targets and the Paper queue, including lists created by child Dart zones.
class NativeScrollBridge {
  NativeScrollBridge({
    required this.clock,
    void Function(void Function())? postFrame,
    void Function(void Function())? postJs,
  }) : _controlledFrames = postFrame != null {
    _stopwatch = clock.stopwatch()..start();
    final native = NativePaperEventDispatcher.currentForScope;
    _nativeQueue = native != null;
    if (native != null) {
      native.onEvent = _receive;
      native.onScrollState = _receiveScrollState;
      _nativeBridges[native] = this;
    }
    dispatcher =
        native ??
        PaperEventDispatcher(
          postFrame: postFrame ?? _postFrame,
          postJs: postJs ?? Timer.run,
          postUi: scheduleMicrotask,
          isOnUi: () => true,
          onEvent: _receive,
        );
  }

  static final _scopes = Expando<NativeScrollBridge>();
  static final _nativeBridges = Expando<NativeScrollBridge>();
  static NativeScrollBridge? forDispatcher(NativePaperEventDispatcher value) =>
      _nativeBridges[value];
  static Object get _scope => eventRuntimeScope ?? GestureBinding.instance;
  static NativeScrollBridge get current => _scopes[_scope] ??=
      NativeScrollBridge(clock: GestureBinding.instance.samplingClock);

  final SamplingClock clock;
  final bool _controlledFrames;
  late final Stopwatch _stopwatch;
  late final bool _nativeQueue;
  late final PaperEventQueue dispatcher;
  final _targets = <int, void Function(NativeScrollEvent)>{};
  final _scrollOwners = <Object, NativeScrollBinding>{};
  final _scrollLeases = <Object, Set<Object>>{};
  final _scrollTargets = <int, NativeScrollBinding>{};
  final _scrollPositions = <ScrollPosition, NativeScrollBinding>{};
  final _viewportLayouts = <RenderObject, NativeScrollViewportLayout>{};
  int _nextScrollGeneration = 1;
  int _nextTarget = 3;
  void Function()? _pendingFrame;
  bool _frameArmed = false;

  int get uptime => nativeUptimeEnabled
      ? nativeUptimeMillis()
      : _stopwatch.elapsedMilliseconds;
  int get wallTime => clock.now().millisecondsSinceEpoch;

  NativeScrollBinding? acquireScrollBinding({
    required Object owner,
    required Object mountLease,
    required ScrollPosition position,
    required int viewId,
  }) {
    final queue = dispatcher;
    if (queue is! NativePaperEventDispatcher) return null;
    var binding = _scrollOwners[owner];
    if (binding != null && binding.identity.viewId != viewId) {
      throw StateError('A mounted native scroll owner changed Flutter views');
    }
    if (binding == null) {
      late final NativeScrollBinding created;
      final target = register((event) => created.deliver(event));
      created = NativeScrollBinding(
        bridge: this,
        identity: NativeScrollIdentity(target, _nextScrollGeneration++, viewId),
        dispatcher: queue,
      );
      binding = created;
      _scrollOwners[owner] = binding;
      _scrollTargets[target] = binding;
    }
    (_scrollLeases[owner] ??= {}).add(mountLease);
    binding.replacePosition(position);
    return binding;
  }

  void releaseScrollBinding({
    required Object owner,
    required Object mountLease,
  }) {
    final leases = _scrollLeases[owner];
    if (leases == null || !leases.remove(mountLease) || leases.isNotEmpty)
      return;
    _scrollLeases.remove(owner);
    final binding = _scrollOwners.remove(owner)!;
    binding.dispose();
    _scrollTargets.remove(binding.identity.target);
    _scrollPositions.removeWhere((_, value) => identical(value, binding));
    _viewportLayouts.removeWhere(
      (_, value) => identical(value.binding, binding),
    );
    unregister(binding.identity.target);
  }

  NativeScrollBinding? bindingForPosition(ScrollPosition position) =>
      _scrollPositions[position];

  bool expectsNativeBinding(ScrollPosition position) =>
      _scrollPositions.containsKey(position);

  /// Called only by a binding while replacing its presentation recipient.
  void didReplaceScrollPosition(
    NativeScrollBinding binding,
    ScrollPosition? previous,
    ScrollPosition next,
  ) {
    if (previous != null && identical(_scrollPositions[previous], binding)) {
      _scrollPositions.remove(previous);
    }
    final existing = _scrollPositions[next];
    if (existing != null && !identical(existing, binding)) {
      throw StateError(
        'One ScrollPosition cannot have two native scroll owners',
      );
    }
    _scrollPositions[next] = binding;
  }

  void recordViewportLayout({
    required RenderObject viewport,
    required NativeScrollBinding binding,
    required double logicalOffset,
    required double density,
  }) {
    final position = binding.position;
    if (position == null || !identical(binding.bridge, this)) return;
    binding.recordInitialLayout(logicalOffset);
    _viewportLayouts[viewport] = NativeScrollViewportLayout(
      binding: binding,
      position: position,
      positionGeneration: binding.positionGeneration,
      logicalOffset: logicalOffset,
      density: density,
    );
  }

  NativeScrollViewportLayout? viewportLayout(RenderObject viewport) =>
      _viewportLayouts[viewport];

  void forgetViewportLayout(
    RenderObject viewport,
    NativeScrollBinding binding,
  ) {
    if (identical(_viewportLayouts[viewport]?.binding, binding)) {
      _viewportLayouts.remove(viewport);
    }
  }

  void _receiveScrollState(Map<String, dynamic> state) =>
      _scrollTargets[state['target']]?.receiveState(state);

  void _receive(PaperEvent event) {
    final type = NativeScrollEventType.values.firstWhere(
      (type) => type.eventName == event.name,
    );
    _targets[event.target]?.call(
      NativeScrollEvent(type, event.timestamp, event.data),
    );
  }

  int register(void Function(NativeScrollEvent) receive) {
    final target = _nextTarget;
    _nextTarget += 2;
    _targets[target] = receive;
    if (dispatcher case final NativePaperEventDispatcher native) {
      native.registerScrollState(target);
    }
    _armFrame();
    return target;
  }

  void unregister(int target) {
    _targets.remove(target);
    if (dispatcher case final NativePaperEventDispatcher native) {
      native.unregisterScrollState(target);
    }
    if (_targets.isEmpty &&
        !_nativeQueue &&
        !_controlledFrames &&
        eventRuntimeScope == null &&
        identical(_scopes[_scope], this)) {
      _scopes[_scope] = null;
    }
  }

  NativeScrollEvents createEvents(int target) => NativeScrollEvents(
    uptime: () => uptime,
    wallTime: () => wallTime,
    onEvent: dispatch,
    target: target,
    nativeDispatch: dispatcher is NativePaperEventDispatcher
        ? (dispatcher as NativePaperEventDispatcher).scrollInput
        : null,
  );

  void dispatch(NativeScrollEvent event) {
    dispatcher.dispatch(
      PaperEvent(
        target: event.data['target'] as int,
        name: event.type.eventName,
        timestamp: event.uptime,
        canCoalesce: event.type == NativeScrollEventType.scroll,
        data: event.data,
        nativeScroll: event.viewId == null
            ? null
            : {'view': event.viewId, 'pixels': event.pixels},
        dataAtDelivery: event.viewId == null
            ? null
            : () {
                for (final view
                    in WidgetsBinding.instance.platformDispatcher.views) {
                  if (view.viewId == event.viewId)
                    return event.dataForDensity(view.devicePixelRatio);
                }
                return event.data;
              },
      ),
    );
    if (!_nativeQueue && !_controlledFrames) {
      _armFrame();
      SchedulerBinding.instance.ensureVisualUpdate();
    }
  }

  void _postFrame(void Function() callback) {
    _pendingFrame = callback;
    _armFrame();
  }

  void _armFrame() {
    if (_nativeQueue ||
        _controlledFrames ||
        _frameArmed ||
        _pendingFrame == null)
      return;
    if (_targets.isEmpty &&
        !dispatcher.hasWork &&
        dispatcher.batchListeners.isEmpty)
      return;
    _frameArmed = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _frameArmed = false;
      if (_targets.isEmpty &&
          !dispatcher.hasWork &&
          dispatcher.batchListeners.isEmpty)
        return;
      final callback = _pendingFrame;
      _pendingFrame = null;
      callback?.call();
    });
  }
}
