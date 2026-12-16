import 'dart:async';
import 'dart:convert';
import 'native_text_gpu_surface.dart';
import 'native_text_raster_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

final _spanHandlers = <int, void Function(Map)>{};

const nativeTextChannel = MethodChannel('com.muselo.app/nativeText');

class NativeTextMetrics extends ChangeNotifier {
  Map<String, Object?> values = const {
    'generation': 0,
    'density': 1.0,
    'scaledDensity': 1.0,
  };
  Future<void>? _initialization;
  Future<void> initialize() => _initialization ??= _initialize();
  Future<void> _initialize() async {
    nativeTextChannel.setMethodCallHandler((call) async {
      if (call.method == 'spanTap') {
        final args = call.arguments as Map;
        _spanHandlers[args['id']]?.call(args);
      }
      if (call.method == 'metricsChanged')
        _set(Map<String, Object?>.from(call.arguments as Map));
    });
    final next = await nativeTextChannel.invokeMapMethod<String, Object?>(
      'getMetrics',
    );
    if (next != null) _set(next);
  }

  void _set(Map<String, Object?> next) {
    if ((next['generation'] as num) < (values['generation'] as num)) return;
    if (jsonEncode(next) == jsonEncode(values)) return;
    values = next;
    notifyListeners();
  }

  int get generation => (values['generation'] as num).toInt();
}

final nativeTextMetrics = NativeTextMetrics();

class NativeTextView extends StatefulWidget {
  final Map<String, Object?> props;
  final ValueChanged<int>? onCreated;
  final ValueChanged<int>? onSpanTap;
  const NativeTextView({
    super.key,
    required this.props,
    this.onCreated,
    this.onSpanTap,
  });
  @override
  State<NativeTextView> createState() => _NativeTextViewState();
}

class _NativeTextViewState extends State<NativeTextView> {
  int? id;
  int _revision = 0;
  @override
  void didUpdateWidget(NativeTextView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _revision++;
  }

  final _interactionMode = ValueNotifier(0);
  int get _mode =>
      (widget.props['selectable'] == true ? 1 : 0) |
      (widget.props['interactive'] == true ? 2 : 0);
  Map<String, Object?> _effectiveProps = const {};
  String? _sentKey;
  @override
  void initState() {
    super.initState();
    nativeTextMetrics.addListener(_metricsChanged);
    unawaited(nativeTextMetrics.initialize());
  }

  void _metricsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _updateNative() async {
    final key = jsonEncode(_effectiveProps);
    if (id == null || !mounted || key == _sentKey) return;
    _sentKey = key;
    await nativeTextChannel.invokeMethod<bool>('update', {
      'id': id,
      'props': _effectiveProps,
    });
  }

  @override
  void dispose() {
    nativeTextMetrics.removeListener(_metricsChanged);
    _spanHandlers.remove(id);
    _interactionMode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prepared = _PreparedTextScope.maybeOf(context);
    _effectiveProps = {
      ...widget.props,
      if (widget.props['interactive'] == true) '_revision': _revision,
      'direction': prepared?.direction ?? Directionality.of(context).name,
      '_metricsGeneration':
          prepared?.generation ?? nativeTextMetrics.generation,
    };
    _interactionMode.value = _mode;
    unawaited(_updateNative());
    return _NativeTextMeasure(
      props: _effectiveProps,
      dpr: prepared?.dpr ?? MediaQuery.devicePixelRatioOf(context),
      prepared: prepared,
      child:
          const bool.fromEnvironment('NATIVE_TEXT_GPU', defaultValue: true) &&
              nativeTextMetrics.values['supportsGlyphTexture'] == true &&
              widget.props['selectable'] != true &&
              widget.props['interactive'] != true
          ? (const bool.fromEnvironment(
                  'NATIVE_TEXT_HARDWARE_IMAGE',
                  defaultValue: true,
                )
                ? NativeTextRasterSurface(
                    props: _effectiveProps,
                    dpr:
                        prepared?.dpr ?? MediaQuery.devicePixelRatioOf(context),
                    fallbackBuilder: _buildPlatformView,
                  )
                : NativeTextGpuSurface(
                    props: _effectiveProps,
                    dpr:
                        prepared?.dpr ?? MediaQuery.devicePixelRatioOf(context),
                  ))
          : _buildPlatformView(context),
    );
  }

  Widget _buildPlatformView(BuildContext context) => PlatformViewLink(
    viewType: 'muselo/nativeText',
    surfaceFactory: (context, controller) => ValueListenableBuilder<int>(
      valueListenable: _interactionMode,
      builder: (context, mode, child) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        hitTestBehavior: mode != 0
            ? PlatformViewHitTestBehavior.opaque
            : PlatformViewHitTestBehavior.transparent,
        gestureRecognizers: mode != 0
            ? {
                if ((mode & 2) != 0)
                  Factory<TapGestureRecognizer>(
                    () => TapGestureRecognizer()..onTap = () {},
                  ),
                if ((mode & 1) != 0)
                  Factory<LongPressGestureRecognizer>(
                    () => LongPressGestureRecognizer()
                      ..onLongPress = () {
                        if (id != null)
                          nativeTextChannel.invokeMethod<bool>('longPress', {
                            'id': id,
                          });
                      },
                  ),
              }
            : const {},
      ),
    ),
    onCreatePlatformView: (params) {
      _interactionMode.value = _mode;
      final controller = PlatformViewsService.initExpensiveAndroidView(
        id: params.id,
        viewType: 'muselo/nativeText',
        layoutDirection: Directionality.of(context),
        creationParams: _effectiveProps,
        creationParamsCodec: const StandardMessageCodec(),
        onFocus: () => params.onFocusChanged(true),
      );
      controller.addOnPlatformViewCreatedListener(params.onPlatformViewCreated);
      controller.addOnPlatformViewCreatedListener((value) async {
        if (!mounted) return;
        _spanHandlers.remove(id);
        id = value;
        _spanHandlers[value] = (args) {
          if (mounted && id == value && args['_revision'] == _revision) {
            widget.onSpanTap?.call(args['link'] as int);
          }
        };
        _sentKey = null;
        await _updateNative();
        if (mounted) widget.onCreated?.call(value);
      });
      controller.create();
      return controller;
    },
  );
}

class _Measurement {
  final Size size;
  final double baseline;
  final bool natural;
  const _Measurement(this.size, this.baseline, this.natural);
}

class _MeasurementRequest {
  final String key, styleKey;
  final double width;
  _MeasurementRequest(this.key, this.styleKey, this.width);
  factory _MeasurementRequest.fromProps(
    Map<String, Object?> props,
    double width,
  ) {
    final args = <String, Object?>{
      for (final key in [
        'text',
        'runs',
        'lineHeightSpans',
        'metricSpans',
        'fontSize',
        'weight',
        'italic',
        'family',
        'lineHeight',
        'letterSpacing',
        'align',
        'direction',
        'textBreakStrategy',
        'maxLines',
        '_metricsGeneration',
      ])
        if (props[key] != null) key: props[key],
      'maxWidthPx': width.isFinite ? width : -1.0,
    };
    return _MeasurementRequest(
      jsonEncode(args),
      jsonEncode({...args}..remove('maxWidthPx')),
      width,
    );
  }
}

class _MeasurementJob {
  final _MeasurementRequest request;
  final int epoch;
  final completer = Completer<_Measurement?>();
  int consumers = 0;
  bool started = false;
  _MeasurementJob(this.request, this.epoch);
}

class _MeasurementLease {
  final Future<_Measurement?> future;
  final _Measurement? immediate;
  void Function()? _release;
  _MeasurementLease(this.future, this.immediate, this._release);
  void release() {
    final callback = _release;
    _release = null;
    callback?.call();
  }
}

class _Measurements with WidgetsBindingObserver {
  _Measurements() {
    WidgetsBinding.instance.addObserver(this);
  }
  final _cache = <String, _Measurement>{};
  final _natural = <String, _Measurement>{};
  final _pending = <String, _MeasurementJob>{};
  final _queued = <String, _MeasurementJob>{};
  int _epoch = 0, _active = 0, _keyCodeUnits = 0;
  bool _drainScheduled = false;
  static const _maxActive = 4;
  static const _maxKeyCodeUnits = 2 * 1024 * 1024;

  @override
  void didHaveMemoryPressure() {
    _epoch++;
    _cache.clear();
    _natural.clear();
    _keyCodeUnits = 0;
  }

  _Measurement? _get(Map<String, _Measurement> cache, String key) {
    final value = cache.remove(key);
    if (value != null) cache[key] = value;
    return value;
  }

  void _put(Map<String, _Measurement> cache, String key, _Measurement value) {
    if (key.length > _maxKeyCodeUnits) return;
    if (cache.remove(key) != null) _keyCodeUnits -= key.length;
    cache[key] = value;
    _keyCodeUnits += key.length;
    void evict(Map<String, _Measurement> target) {
      final first = target.keys.first;
      target.remove(first);
      _keyCodeUnits -= first.length;
    }

    while (cache.length > 512) {
      evict(cache);
    }
    while (_keyCodeUnits > _maxKeyCodeUnits) {
      evict(_cache.isNotEmpty ? _cache : _natural);
    }
  }

  _MeasurementLease obtain(_MeasurementRequest request) {
    final natural = _get(_natural, request.styleKey);
    final cached =
        natural != null &&
            (request.width < 0 || request.width >= natural.size.width)
        ? natural
        : _get(_cache, request.key);
    if (cached != null)
      return _MeasurementLease(Future.value(cached), cached, null);
    final job = _pending.putIfAbsent(request.key, () {
      final job = _MeasurementJob(request, _epoch);
      _queued[request.key] = job;
      return job;
    });
    job.consumers++;
    _scheduleDrain();
    return _MeasurementLease(job.completer.future, null, () {
      job.consumers--;
      if (job.consumers == 0 && !job.started) {
        _queued.remove(request.key);
        _pending.remove(request.key);
        job.completer.complete(null);
      }
    });
  }

  void _scheduleDrain() {
    if (_drainScheduled) return;
    _drainScheduled = true;
    scheduleMicrotask(() {
      _drainScheduled = false;
      while (_active < _maxActive && _queued.isNotEmpty) {
        final job = _queued.remove(_queued.keys.first)!;
        job.started = true;
        _active++;
        unawaited(_dispatch(job));
      }
    });
  }

  Future<void> _dispatch(_MeasurementJob job) async {
    try {
      final args = jsonDecode(job.request.key) as Map<String, dynamic>;
      final m = await nativeTextChannel.invokeMapMethod<String, Object?>(
        'measure',
        args,
      );
      if (m == null) throw StateError('Native text measurement returned null');
      if (job.consumers == 0 ||
          m['generation'] != args['_metricsGeneration'] ||
          m['generation'] != nativeTextMetrics.generation) {
        job.completer.complete(null);
        return;
      }
      final lines = (m['lines'] as List).cast<Map>();
      final value = _Measurement(
        Size((m['width'] as num).toDouble(), (m['height'] as num).toDouble()),
        (m['baseline'] as num).toDouble(),
        lines.length == 1 &&
            (m['width'] as num) >= (lines.single['width'] as num),
      );
      if (job.epoch == _epoch) {
        _put(_cache, job.request.key, value);
        if (value.natural) _put(_natural, job.request.styleKey, value);
      }
      job.completer.complete(value);
    } catch (error, stack) {
      if (job.consumers == 0) {
        job.completer.complete(null);
      } else {
        job.completer.completeError(error, stack);
      }
    } finally {
      if (identical(_pending[job.request.key], job))
        _pending.remove(job.request.key);
      _active--;
      _scheduleDrain();
    }
  }
}

class _OwnedMeasurement {
  final _MeasurementLease lease;
  _Measurement? value;
  Object? error;
  StackTrace? stack;
  _OwnedMeasurement(this.lease) : value = lease.immediate;
}

final _measurements = _Measurements();

/// Commits a fixed-width text group only after all native measurements arrive.
/// While a replacement is pending, its previous widgets and measured geometry
/// stay mounted. The first group has no content until its native layout exists.
/// This is scoped to consumers that commit a complete native layout batch.
class NativeTextLayoutBatch extends StatefulWidget {
  final List<Map<String, Object?>> texts;
  final double width;
  final Widget child;

  /// Keeps the viewport mounted while committing its text and width together.
  final Widget Function(Widget child, double width)? layoutBuilder;
  const NativeTextLayoutBatch({
    super.key,
    required this.texts,
    required this.width,
    required this.child,
    this.layoutBuilder,
  });
  @override
  State<NativeTextLayoutBatch> createState() => _NativeTextLayoutBatchState();
}

class _NativeTextLayoutBatchState extends State<NativeTextLayoutBatch> {
  String? _requestedKey, _committedKey;
  int _request = 0;
  final _leases = <_MeasurementLease>[];
  Map<String, _Measurement>? _committed;
  Widget? _committedChild;
  double _committedDpr = 1;
  double _committedWidth = 0;
  int _committedGeneration = 0;
  String _committedDirection = 'ltr';
  Object? _error;
  StackTrace? _stack;

  @override
  void initState() {
    super.initState();
    nativeTextMetrics.addListener(_metricsChanged);
    unawaited(nativeTextMetrics.initialize());
  }

  void _metricsChanged() {
    if (mounted) setState(() {});
  }

  void _release() {
    for (final lease in _leases) {
      lease.release();
    }
    _leases.clear();
  }

  @override
  void dispose() {
    _request++;
    _release();
    nativeTextMetrics.removeListener(_metricsChanged);
    super.dispose();
  }

  void _prepare(
    String key,
    List<_MeasurementRequest> requests,
    double dpr,
    int generation,
    String direction,
  ) {
    _release();
    final revision = ++_request;
    _requestedKey = key;
    _error = null;
    _stack = null;
    final values = <String, _Measurement>{};
    final pending = <Future<void>>[];
    for (final request in requests) {
      final lease = _measurements.obtain(request);
      _leases.add(lease);
      if (lease.immediate != null) {
        values[request.key] = lease.immediate!;
      } else {
        pending.add(
          lease.future.then((value) {
            if (value != null) values[request.key] = value;
          }),
        );
      }
    }
    void commit() {
      _committedKey = key;
      _committed = values;
      _committedChild = widget.child;
      _committedDpr = dpr;
      _committedWidth = widget.width;
      _committedGeneration = generation;
      _committedDirection = direction;
      _release();
    }

    if (pending.isEmpty) {
      commit();
      return;
    }
    unawaited(
      Future.wait(pending).then<void>(
        (_) {
          if (!mounted || revision != _request) return;
          if (values.length != requests.length) return;
          setState(commit);
        },
        onError: (Object error, StackTrace stack) {
          if (!mounted || revision != _request) return;
          _release();
          setState(() {
            _error = error;
            _stack = stack;
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final generation = nativeTextMetrics.generation;
    final direction = Directionality.of(context).name;
    final requests = <String, _MeasurementRequest>{};
    for (final text in widget.texts) {
      final request = _MeasurementRequest.fromProps({
        ...text,
        'direction': direction,
        '_metricsGeneration': generation,
      }, widget.width * dpr);
      requests[request.key] = request;
    }
    final key = jsonEncode([dpr, ...requests.keys]);
    if (key != _requestedKey) {
      _prepare(key, requests.values.toList(), dpr, generation, direction);
    }
    if (_error != null) Error.throwWithStackTrace(_error!, _stack!);
    if (_committed == null && widget.layoutBuilder == null) {
      return const SizedBox.shrink();
    }
    if (_committedKey == key) _committedChild = widget.child;
    return _PreparedTextScope(
      values: _committed ?? const {},
      dpr: _committedDpr,
      generation: _committedGeneration,
      direction: _committedDirection,
      pending: _committedKey != key,
      currentKeys: requests.keys.toSet(),
      child:
          widget.layoutBuilder?.call(
            _committedChild ?? const SizedBox.shrink(),
            _committed == null ? widget.width : _committedWidth,
          ) ??
          _committedChild!,
    );
  }
}

class _PreparedTextScope extends InheritedWidget {
  final Map<String, _Measurement> values;
  final double dpr;
  final int generation;
  final String direction;
  final bool pending;
  final Set<String> currentKeys;
  const _PreparedTextScope({
    required this.values,
    required this.dpr,
    required this.generation,
    required this.direction,
    required this.pending,
    required this.currentKeys,
    required super.child,
  });
  static _PreparedTextScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PreparedTextScope>();
  @override
  bool updateShouldNotify(_PreparedTextScope oldWidget) =>
      !identical(values, oldWidget.values) ||
      pending != oldWidget.pending ||
      !setEquals(currentKeys, oldWidget.currentKeys);
}

class _NativeTextMeasure extends SingleChildRenderObjectWidget {
  final Map<String, Object?> props;
  final double dpr;
  final _PreparedTextScope? prepared;
  const _NativeTextMeasure({
    required this.props,
    required this.dpr,
    required this.prepared,
    required super.child,
  });
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _NativeTextBox(props, dpr, prepared);
  @override
  void updateRenderObject(BuildContext context, _NativeTextBox r) =>
      r.update(props, dpr, prepared);
}

/// Whether a laid-out subtree has authoritative native text measurements.
/// Consumers such as scroll-to-index must not treat provisional TextPainter
/// geometry as a completed Android onLayout observation.
bool nativeTextMeasurementsReady(RenderObject root) {
  var ready = true;
  void visit(RenderObject object) {
    if (object is _NativeTextBox && !object._layoutReady) ready = false;
    object.visitChildren(visit);
  }

  visit(root);
  return ready;
}

class _NativeTextBox extends RenderProxyBox {
  Map<String, Object?> props;
  double dpr;
  _PreparedTextScope? prepared;
  _NativeTextBox(this.props, this.dpr, this.prepared);
  bool _layoutReady = false;
  void update(
    Map<String, Object?> next,
    double density,
    _PreparedTextScope? scope,
  ) {
    if (jsonEncode(next) == jsonEncode(props) &&
        density == dpr &&
        identical(prepared, scope))
      return;
    prepared = scope;
    if (density != dpr ||
        _MeasurementRequest.fromProps(next, 0).styleKey !=
            _MeasurementRequest.fromProps(props, 0).styleKey) {
      _clearMeasurements();
    }
    props = next;
    dpr = density;
    markNeedsLayout();
  }

  final _queries = <String, _OwnedMeasurement>{};
  _Measurement? _naturalMeasurement;

  void _clearMeasurements() {
    _layoutReady = false;
    for (final query in _queries.values) {
      query.lease.release();
    }
    _queries.clear();
    _naturalMeasurement = null;
  }

  _Measurement? _obtain(double width) {
    final pinned =
        prepared?.values[_MeasurementRequest.fromProps(props, width).key];
    if (pinned != null) return pinned;
    final natural = _naturalMeasurement;
    if (natural != null && (width < 0 || width >= natural.size.width))
      return natural;
    final request = _MeasurementRequest.fromProps(props, width);
    final previous = _queries.remove(request.key);
    if (previous != null) {
      _queries[request.key] = previous;
      if (previous.error != null)
        Error.throwWithStackTrace(previous.error!, previous.stack!);
      return previous.value;
    }
    final lease = _measurements.obtain(request);
    final query = _OwnedMeasurement(lease);
    _queries[request.key] = query;
    while (_queries.length > 8) {
      _queries.remove(_queries.keys.first)!.lease.release();
    }
    if (query.value != null) {
      if (query.value!.natural) _naturalMeasurement = query.value;
      return query.value;
    }
    unawaited(
      lease.future.then<void>(
        (value) {
          query.lease.release();
          if (!identical(_queries[request.key], query)) return;
          query.value = value;
          if (value?.natural == true) _naturalMeasurement = value;
          if (value != null && attached) markNeedsLayout();
        },
        onError: (Object error, StackTrace stack) {
          query.lease.release();
          if (!identical(_queries[request.key], query)) return;
          query.error = error;
          query.stack = stack;
          if (attached) markNeedsLayout();
        },
      ),
    );
    return null;
  }

  @override
  void detach() {
    super.detach();
    scheduleMicrotask(() {
      if (!attached) _clearMeasurements();
    });
  }

  @override
  void dispose() {
    _clearMeasurements();
    super.dispose();
  }

  Size measured(double width) {
    final native = _obtain(width * dpr);
    if (native != null) return native.size / dpr;
    final p = TextPainter(
      text: TextSpan(
        text: props['runs'] == null ? props['text'] as String : null,
        style: TextStyle(fontSize: (props['fontSize'] as num).toDouble()),
        children: (props['runs'] as List?)?.map((item) {
          final run = item as Map;
          final fs = (run['fontSize'] as num).toDouble();
          return TextSpan(
            text: (props['text'] as String).substring(
              run['start'] as int,
              run['end'] as int,
            ),
            style: TextStyle(
              fontSize: fs,
              fontFamily: run['family'] as String?,
              fontWeight: FontWeight.values[(run['weight'] as int) ~/ 100 - 1],
              fontStyle: run['italic'] == true
                  ? FontStyle.italic
                  : FontStyle.normal,
              letterSpacing: (run['letterSpacing'] as num?)?.toDouble(),
              height: run['lineHeight'] == null
                  ? null
                  : (run['lineHeight'] as num) / fs,
            ),
          );
        }).toList(),
      ),
      textDirection: props['direction'] == 'rtl'
          ? TextDirection.rtl
          : TextDirection.ltr,
      maxLines: props['maxLines'] as int?,
    )..layout(maxWidth: width);
    final size = p.size;
    p.dispose();
    return size;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(measured(constraints.maxWidth));
  @override
  double computeMinIntrinsicWidth(double height) => measured(0).width;
  @override
  double computeMaxIntrinsicWidth(double height) =>
      measured(double.infinity).width;
  @override
  double computeMinIntrinsicHeight(double width) => measured(width).height;
  @override
  double computeMaxIntrinsicHeight(double width) => measured(width).height;
  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final m = _obtain(constraints.maxWidth * dpr);
    return m == null ? null : m.baseline / dpr;
  }

  @override
  bool hitTestSelf(Offset position) => true;
  @override
  void performLayout() {
    size = computeDryLayout(constraints);
    final requestKey = _MeasurementRequest.fromProps(
      props,
      constraints.maxWidth * dpr,
    ).key;
    _layoutReady =
        (prepared?.pending != true ||
            prepared!.currentKeys.contains(requestKey)) &&
        _obtain(constraints.maxWidth * dpr) != null;
    child?.layout(BoxConstraints.tight(size), parentUsesSize: false);
  }
}
