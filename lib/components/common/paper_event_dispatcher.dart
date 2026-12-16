class PaperEvent {
  PaperEvent({
    required this.target,
    required this.name,
    required this.timestamp,
    required Map<String, dynamic> data,
    this.nativeScroll,
    this.dataAtDelivery,
    this.canCoalesce = true,
    this.coalescingKey = 0,
    this.onDispose,
  }) : _data = data;

  final int target, timestamp, coalescingKey;
  final String name;
  final bool canCoalesce;
  Map<String, dynamic> _data;
  Map<String, dynamic> get data => _data;
  final Map<String, Object?>? nativeScroll;
  final Map<String, dynamic> Function()? dataAtDelivery;
  void resolveDataForDelivery() {
    if (dataAtDelivery != null) _data = dataAtDelivery!();
  }

  final void Function()? onDispose;
  bool initialized = true;

  PaperEvent coalesce(PaperEvent previous) =>
      timestamp >= previous.timestamp ? this : previous;

  void dispose() {
    initialized = false;
    onDispose?.call();
  }
}

/// Paper's staging, frame transfer and JS dispatch are separate boundaries.
/// Schedulers enqueue work; they must not invoke callbacks synchronously.
abstract interface class PaperEventQueue {
  List<void Function(PaperEvent)> get listeners;
  List<void Function()> get batchListeners;
  bool get hasWork;
  void dispatch(PaperEvent event);
}

class PaperEventDispatcher implements PaperEventQueue {
  PaperEventDispatcher({
    required this.postFrame,
    required this.postJs,
    required this.postUi,
    required this.isOnUi,
    required this.onEvent,
  });

  final void Function(void Function()) postFrame, postJs, postUi;
  final bool Function() isOnUi;
  final void Function(PaperEvent) onEvent;
  final listeners = <void Function(PaperEvent)>[];
  final batchListeners = <void Function()>[];
  final _staged = <PaperEvent>[];
  final _queued = <PaperEvent?>[];
  final _cookies = <int, int>{};
  final _eventTypes = <String, int>{};
  int _nextType = 0;
  bool _posted = false, _scheduled = false;

  bool get hasWork => _staged.isNotEmpty || _queued.isNotEmpty || _scheduled;

  void dispatch(PaperEvent event) {
    if (!event.initialized) {
      throw StateError("Dispatched event hasn't been initialized");
    }
    for (final listener in [...listeners]) {
      listener(event);
    }
    _staged.add(event);
    dispatchAllEvents();
  }

  void dispatchAllEvents() {
    if (_posted) return;
    if (isOnUi()) {
      _maybePost();
    } else {
      postUi(_maybePost);
    }
  }

  void _maybePost() {
    if (_posted) return;
    _posted = true;
    postFrame(_frame);
  }


  int _cookie(PaperEvent event) {
    final type = _eventTypes.putIfAbsent(event.name, () {
      final value = _nextType;
      _nextType = (_nextType + 1).toSigned(16);
      return value;
    });
    return event.target.toSigned(32) |
        ((type & 0xffff) << 32) |
        ((event.coalescingKey & 0xffff) << 48);
  }

  void _frame() {
    postFrame(_frame);
    for (final event in _staged) {
      if (!event.canCoalesce) {
        _queued.add(event);
        continue;
      }
      final cookie = _cookie(event);
      final index = _cookies[cookie];
      if (index == null) {
        _cookies[cookie] = _queued.length;
        _queued.add(event);
        continue;
      }
      final previous = _queued[index]!;
      final combined = event.coalesce(previous);
      if (!identical(combined, previous)) {
        _cookies[cookie] = _queued.length;
        _queued[index] = null;
        _queued.add(combined);
        previous.dispose();
      } else {
        event.dispose();
      }
    }
    _staged.clear();
    if (!_scheduled) {
      _scheduled = true;
      postJs(_dispatch);
    }
  }

  void _dispatch() {
    _scheduled = false;
    if (_queued.isNotEmpty) {
      final ordered = _queued.indexed.toList()
        ..sort((a, b) {
          final left = a.$2, right = b.$2;
          final comparison = left == null
              ? (right == null ? 0 : -1)
              : right == null
              ? 1
              : left.timestamp.compareTo(right.timestamp);
          return comparison == 0 ? a.$1.compareTo(b.$1) : comparison;
        });
      for (var i = 0; i < ordered.length; i++) {
        _queued[i] = ordered[i].$2;
      }
      for (var i = 0; i < _queued.length; i++) {
        final event = _queued[i];
        if (event == null) continue;
        event.resolveDataForDelivery();
        onEvent(event);
        event.dispose();
      }
      _queued.clear();
      _cookies.clear();
    }
    for (final listener in [...batchListeners]) {
      listener();
    }
  }
}
