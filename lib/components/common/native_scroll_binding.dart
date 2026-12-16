import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../utils/view_measurement.dart';
import 'native_paper_event_dispatcher.dart';
import 'native_scroll_bridge.dart';
import 'native_scroll_events.dart';
import 'native_scroll_gestures.dart';
import 'native_scroll_lifecycle.dart';

class NativeScrollIdentity {
  const NativeScrollIdentity(this.target, this.generation, this.viewId);
  final int target, generation, viewId;
}

class NativeScrollPresentation {
  const NativeScrollPresentation({
    required this.revision,
    required this.physicalX,
    required this.physicalY,
    required this.requestId,
    required this.activelyScrolling,
    required this.consumedInputSequence,
    this.smoothRequestId = 0,
  });
  final int revision, physicalX, physicalY, requestId;
  final bool activelyScrolling;
  final int consumedInputSequence;
  final int smoothRequestId;
}

/// The offset that actually participated in this viewport's last layout.
/// A replaced position invalidates the sample until that viewport lays out.
class NativeScrollViewportLayout {
  const NativeScrollViewportLayout({
    required this.binding,
    required this.position,
    required this.positionGeneration,
    required this.logicalOffset,
    required this.density,
  });
  final NativeScrollBinding binding;
  final ScrollPosition position;
  final int positionGeneration;
  final double logicalOffset, density;
}

/// One logical ScrollView owns one producer, even when it contains many slivers
/// or Flutter replaces its ScrollPosition. Native state owns command offsets.
class NativeScrollBinding {
  NativeScrollBinding({
    required this.bridge,
    required this.identity,
    required this.dispatcher,
  }) {
    events = NativeScrollEvents(
      uptime: () => bridge.uptime,
      wallTime: () => bridge.wallTime,
      onEvent: bridge.dispatch,
      target: identity.target,
      nativeDispatch: (state, type, vx, vy) {
        if (_disposed) return;
        final sequence = type == null ? ++_submittedInputSequence : 0;
        dispatcher.enqueueScrollInput(
          identity.target,
          identity.generation,
          state,
          type,
          vx,
          vy,
          notifySameOffset: _notifySameOffset,
          inputSequence: sequence,
          updatePosition: _updatePosition,
        );
      },
    );
    scrollNodeTag = dispatcher.createClippingNode(
      2,
      target: identity.target,
      generation: identity.generation,
      view: identity.viewId,
    );
    events.viewId = identity.viewId;
    lifecycle = NativeScrollLifecycle(
      events: events,
      scheduleFrame: scheduleNativeScrollFrame,
      prepareEvent: _samplePositionMetrics,
    );
  }

  final NativeScrollBridge bridge;
  final NativeScrollIdentity identity;
  final NativePaperEventDispatcher dispatcher;
  late final NativeScrollEvents events;
  late final NativeScrollLifecycle lifecycle;
  late final int scrollNodeTag;
  final _consumers = <Object, void Function(NativeScrollEvent)>{};
  ScrollPosition? _position;
  ScrollPosition? get position => _position;
  int positionGeneration = 0;
  int observedRevision = -1, presentedRevision = -1;
  int _presentedPositionGeneration = -1;
  double? _presentedDensity;
  NativeScrollPresentation? latestState;
  VoidCallback? beforeDrop;
  bool _disposed = false, _hasMetrics = false;
  int _synchronizingDepth = 0;
  ScrollPosition? _presentingPosition;
  double? _presentingLogicalOffset;
  bool _initialOffsetPublished = false, _awaitingInitialOffset = true;
  double? _initialLogicalOffset;
  Axis? _initialAxis;
  int _initialLayoutPositionGeneration = -1;
  bool _notifySameOffset = false;
  bool _updatePosition = true;
  int _submittedInputSequence = 0;
  int _nextRequestId = 1;
  int _gestureGeneration = 0;
  final _nativeSmoothRequests = <int, (int, int)>{};
  int? _presentationFrame;
  bool get synchronizingNativeOffset => _synchronizingDepth != 0;
  bool get _isPresentationEcho =>
      synchronizingNativeOffset &&
      identical(_position, _presentingPosition) &&
      _position?.pixels == _presentingLogicalOffset;

  /// Keep the last completed layout sample until the first graph publication.
  /// This includes initialScrollOffset and PageStorage restoration, rather
  /// than treating the UI owner's newly created zero as restored state.
  void recordInitialLayout(double logicalOffset) {
    if (_disposed || _initialOffsetPublished) return;
    final current = _position;
    if (current == null) return;
    _initialLogicalOffset = logicalOffset;
    _initialAxis = axisDirectionToAxis(current.axisDirection);
    _initialLayoutPositionGeneration = positionGeneration;
  }

  /// Graph publication calls this after installing content and viewport
  /// layout. The UI owner atomically declines stale restoration if a command
  /// or real physical input has already taken ownership of its offset.
  bool publishInitialOffset() {
    final offset = _initialLogicalOffset, axis = _initialAxis;
    if (_disposed ||
        _initialOffsetPublished ||
        offset == null ||
        axis == null ||
        _initialLayoutPositionGeneration != positionGeneration) {
      return false;
    }
    dispatcher.enqueueClippingOperation([
      19,
      scrollNodeTag,
      axis == Axis.horizontal ? offset : 0.0,
      axis == Axis.vertical ? offset : 0.0,
    ]);
    _initialOffsetPublished = true;
    return true;
  }

  void replacePosition(ScrollPosition next) {
    if (_disposed || identical(next, _position)) return;
    final previous = _position;
    previous?.removeListener(_rawScroll);
    _position = next;
    positionGeneration++;
    bridge.didReplaceScrollPosition(this, previous, next);
    next.addListener(_rawScroll);
    refreshSnapshot();
  }

  void subscribe(Object consumer, void Function(NativeScrollEvent) receive) =>
      _consumers[consumer] = receive;
  void unsubscribe(Object consumer) => _consumers.remove(consumer);

  void deliver(NativeScrollEvent event) {
    if (_disposed) return;
    for (final receive in List.of(_consumers.values)) {
      receive(event);
    }
  }

  void configureMetrics({
    required double density,
    required double viewportWidth,
    required double viewportHeight,
    required double contentWidth,
    required double contentHeight,
  }) {
    final changedDensity = events.density != density;
    events.density = density;
    int pixel(double value) => measurementRoundPixel(value * density);
    events.width = pixel(viewportWidth);
    events.height = pixel(viewportHeight);
    events.contentWidth = pixel(contentWidth);
    events.contentHeight = pixel(contentHeight);
    _hasMetrics = true;
    _samplePositionMetrics();
    if (changedDensity) _presentLatest();
  }

  void _samplePositionMetrics() {
    final current = _position;
    if (current == null || !current.hasPixels) return;
    final value = measurementRoundPixel(current.pixels * events.density);
    if (axisDirectionToAxis(current.axisDirection) == Axis.horizontal) {
      events.x = value;
    } else {
      events.y = value;
    }
  }

  void _rawScroll() {
    if (_disposed || !_hasMetrics) return;
    final previousX = events.x, previousY = events.y;
    _samplePositionMetrics();
    if (_isPresentationEcho) return;
    if (events.x != previousX || events.y != previousY) {
      lifecycle.scrollChanged();
    }
  }

  void scrollNotification(ScrollNotification event) {
    if (_disposed || !_hasMetrics || _isPresentationEcho) return;
    _samplePositionMetrics();
    if (event is ScrollUpdateNotification && (event.scrollDelta ?? 0) == 0) {
      _notifySameOffset = true;
      _updatePosition = false;
      try {
        lifecycle.scrollChanged();
      } finally {
        _notifySameOffset = false;
        _updatePosition = true;
      }
    }
  }

  void scrollGesture(NativeScrollGestureNotification event) {
    if (_disposed || !_hasMetrics) return;
    _samplePositionMetrics();
    switch (event.phase) {
      case NativeScrollGesturePhase.down:
        lifecycle.down();
      case NativeScrollGesturePhase.begin:
        _gestureGeneration++;
        lifecycle.beginDrag();
      case NativeScrollGesturePhase.up:
        lifecycle.up(
          event.velocity.dx * events.density / 1000,
          event.velocity.dy * events.density / 1000,
        );
      case NativeScrollGesturePhase.cancel:
        lifecycle.cancelDrag();
    }
  }

  int enqueueNativeSmoothScroll(double offset) {
    final requestId = _nextRequestId;
    _nativeSmoothRequests[requestId] = (positionGeneration, _gestureGeneration);
    return enqueueCommand('scrollTo', [0.0, offset, true]);
  }

  int enqueueCommand(Object command, List<Object?> args) {
    if (_disposed) throw StateError('The native scroll owner was disposed');
    final requestId = _nextRequestId++;
    dispatcher.enqueueScrollCommand(
      identity.target,
      identity.generation,
      requestId,
      command,
      args,
    );
    _schedulePresentation();
    return requestId;
  }

  void refreshSnapshot() {
    if (_disposed) return;
    final snapshot = dispatcher.readScrollViewState(
      identity.target,
      identity.generation,
    );
    if (snapshot != null) receiveState(snapshot);
  }

  void receiveState(Map<String, dynamic> value) {
    if (_disposed ||
        value['target'] != identity.target ||
        value['generation'] != identity.generation ||
        value['view'] != identity.viewId)
      return;
    final revision = (value['revision'] as num).toInt();
    if (revision < observedRevision) return;
    final initialized = value['initialized'] == true;
    final offsetEstablished = value['offsetEstablished'] is bool
        ? value['offsetEstablished'] == true
        : initialized || ((value['requestId'] as num?)?.toInt() ?? 0) > 0;
    if (offsetEstablished) _awaitingInitialOffset = false;
    if (revision > observedRevision) {
      observedRevision = revision;
      latestState = NativeScrollPresentation(
        revision: revision,
        physicalX: (value['x'] as num).toInt(),
        physicalY: (value['y'] as num).toInt(),
        requestId: (value['requestId'] as num).toInt(),
        smoothRequestId: (value['smoothRequestId'] as num?)?.toInt() ?? 0,
        activelyScrolling: value['activelyScrolling'] as bool,
        consumedInputSequence:
            (value['consumedInputSequence'] as num?)?.toInt() ?? 0,
      );
    }
    _presentLatest();
  }

  void _schedulePresentation() {
    if (_disposed || _presentationFrame != null) return;
    _presentationFrame = SchedulerBinding.instance.scheduleFrameCallback((_) {
      _presentationFrame = null;
      if (_disposed) return;
      refreshSnapshot();
      _presentLatest();
    });
  }

  void _presentLatest() {
    final state = latestState, current = _position;
    if (_disposed || state == null || current == null || !current.hasPixels)
      return;
    if (_awaitingInitialOffset) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (_nativeSmoothRequests.containsKey(state.smoothRequestId)) {
      if (phase == SchedulerPhase.persistentCallbacks ||
          phase == SchedulerPhase.postFrameCallbacks) {
        _schedulePresentation();
        return;
      }
      final request = _nativeSmoothRequests[state.smoothRequestId]!;
      _nativeSmoothRequests.removeWhere((id, _) => id <= state.smoothRequestId);
      if (request == (positionGeneration, _gestureGeneration) &&
          current is NativeScrollGesturePosition) {
        current.acceptNativeSmoothScroll();
        if (_disposed ||
            !identical(current, _position) ||
            !identical(state, latestState))
          return;
      }
    }
    if (state.consumedInputSequence < _submittedInputSequence) return;
    if (synchronizingNativeOffset) {
      _schedulePresentation();
      return;
    }
    var density = events.density;
    for (final view in WidgetsBinding.instance.platformDispatcher.views) {
      if (view.viewId == identity.viewId) {
        density = view.devicePixelRatio;
        break;
      }
    }
    if (presentedRevision == state.revision &&
        _presentedPositionGeneration == positionGeneration &&
        _presentedDensity == density)
      return;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.postFrameCallbacks) {
      _schedulePresentation();
      return;
    }
    final horizontal =
        axisDirectionToAxis(current.axisDirection) == Axis.horizontal;
    final physical = horizontal ? state.physicalX : state.physicalY;
    final logical = physical / density;
    final recipientGeneration = positionGeneration;
    final submittedBeforePresentation = _submittedInputSequence;
    _synchronizingDepth++;
    _presentingPosition = current;
    _presentingLogicalOffset = logical;
    try {
      if (current.pixels != logical) {
        if (current is NativeScrollGesturePosition) {
          current.applyNativeOffset(logical);
        } else {
          // ignore: invalid_use_of_protected_member
          current.forcePixels(logical);
        }
      }
      if (_disposed ||
          !identical(current, _position) ||
          recipientGeneration != positionGeneration ||
          !identical(state, latestState) ||
          submittedBeforePresentation != _submittedInputSequence)
        return;
      events.x = state.physicalX;
      events.y = state.physicalY;
      presentedRevision = state.revision;
      _presentedPositionGeneration = positionGeneration;
      _presentedDensity = density;
    } finally {
      _synchronizingDepth--;
      if (_synchronizingDepth == 0) {
        _presentingPosition = null;
        _presentingLogicalOffset = null;
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    final detachGraph = beforeDrop;
    beforeDrop = null;
    detachGraph?.call();
    _disposed = true;
    _position?.removeListener(_rawScroll);
    _position = null;
    _consumers.clear();
    _nativeSmoothRequests.clear();
    lifecycle.dispose();
    if (_presentationFrame case final frame?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(frame);
      _presentationFrame = null;
    }
    dispatcher.enqueueClippingOperation([16, scrollNodeTag]);
  }
}

/// Place inside the Scrollable and outside its viewport, so every sliver sees
/// one stable native owner. Position replacement does not replace this State.
class NativeScrollOwner extends StatefulWidget {
  const NativeScrollOwner({super.key, required this.child});
  final Widget child;
  @override
  State<NativeScrollOwner> createState() => _NativeScrollOwnerState();
}

class _NativeScrollOwnerState extends State<NativeScrollOwner> {
  NativeScrollBridge? _bridge;
  ScrollableState? _owner;
  NativeScrollBinding? _binding;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateOwner();
  }

  void _updateOwner() {
    final bridge = NativeScrollBridge.current;
    final owner = Scrollable.of(context);
    if (!identical(_bridge, bridge) || !identical(_owner, owner)) {
      if (_owner case final previous?) {
        _bridge?.releaseScrollBinding(owner: previous, mountLease: this);
      }
      _bridge = bridge;
      _owner = owner;
    }
    _binding = bridge.acquireScrollBinding(
      owner: owner,
      mountLease: this,
      position: owner.position,
      viewId: View.of(context).viewId,
    );
  }

  @override
  Widget build(BuildContext context) {
    _updateOwner();
    return _NativeScrollLayoutObserver(
      binding: _binding,
      density: View.of(context).devicePixelRatio,
      child: widget.child,
    );
  }

  @override
  void dispose() {
    if (_owner case final owner?) {
      _bridge?.releaseScrollBinding(owner: owner, mountLease: this);
    }
    super.dispose();
  }
}

class _NativeScrollLayoutObserver extends SingleChildRenderObjectWidget {
  const _NativeScrollLayoutObserver({
    required this.binding,
    required this.density,
    required super.child,
  });
  final NativeScrollBinding? binding;
  final double density;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _NativeScrollLayoutBox(binding, density);
  @override
  void updateRenderObject(
    BuildContext context,
    _NativeScrollLayoutBox renderObject,
  ) {
    renderObject.configure(binding, density);
  }
}

class _NativeScrollLayoutBox extends RenderProxyBox {
  _NativeScrollLayoutBox(this.binding, this.density);
  NativeScrollBinding? binding;
  double density;
  RenderObject? _viewport;

  void configure(NativeScrollBinding? next, double nextDensity) {
    if (!identical(next, binding)) _forget();
    binding = next;
    density = nextDensity;
    markNeedsLayout();
  }

  void _forget() {
    final current = binding, viewport = _viewport;
    if (current != null && viewport != null) {
      current.bridge.forgetViewportLayout(viewport, current);
    }
    _viewport = null;
  }

  @override
  void performLayout() {
    super.performLayout();
    final current = binding, position = binding?.position;
    if (current == null || position == null || !position.hasPixels) return;
    RenderViewportBase? viewport;
    void find(RenderObject object) {
      if (object is RenderViewportBase) {
        if (identical(object.offset, position)) viewport = object;
        return;
      }
      object.visitChildren(find);
    }

    if (child case final root?) find(root);
    if (viewport == null) return;
    if (!identical(_viewport, viewport)) _forget();
    _viewport = viewport;
    current.bridge.recordViewportLayout(
      viewport: viewport!,
      binding: current,
      logicalOffset: position.pixels,
      density: density,
    );
  }

  @override
  void detach() {
    _forget();
    super.detach();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }
}
