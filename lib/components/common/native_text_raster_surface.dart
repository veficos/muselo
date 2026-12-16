import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'native_text_view.dart' show nativeTextChannel, nativeTextMetrics;

class _RasterJob {
  final String key;
  final int cacheEpoch;
  final completer = Completer<Uint8List?>();
  int consumers = 0;
  bool started = false;
  _RasterJob(this.key, this.cacheEpoch);
}

class _RasterLease {
  final Future<Uint8List?> future;
  void Function()? _release;
  _RasterLease(this.future, this._release);
  void release() {
    final callback = _release;
    _release = null;
    callback?.call();
  }
}

class _RasterCache with WidgetsBindingObserver {
  _RasterCache() { WidgetsBinding.instance.addObserver(this); }
  final _ready = <String, Uint8List>{};
  final _pending = <String, _RasterJob>{};
  final _queued = <String, _RasterJob>{};
  int _bytes = 0;
  int _keyCodeUnits = 0;
  int _cacheEpoch = 0;
  int _active = 0;
  bool _drainScheduled = false;
  static const _maxActive = 4;
  static const _maxKeyCodeUnits = 2 * 1024 * 1024;

  @override
  void didHaveMemoryPressure() {
    _cacheEpoch++;
    _ready.clear();
    _bytes = 0;
    _keyCodeUnits = 0;
  }

  void discard(String key, Uint8List bytes) {
    if (!identical(_ready[key], bytes)) return;
    _ready.remove(key);
    _bytes -= bytes.length;
    _keyCodeUnits -= key.length;
  }

  _RasterLease obtain(String key) {
    final cached = _ready.remove(key);
    if (cached != null) {
      _ready[key] = cached;
      return _RasterLease(Future.value(cached), null);
    }
    final job = _pending.putIfAbsent(key, () {
      final job = _RasterJob(key, _cacheEpoch);
      _queued[key] = job;
      return job;
    });
    job.consumers++;
    _scheduleDrain();
    return _RasterLease(job.completer.future, () {
      job.consumers--;
      if (job.consumers == 0 && !job.started) {
        _queued.remove(key);
        _pending.remove(key);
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

  Future<void> _dispatch(_RasterJob job) async {
    try {
      final args = jsonDecode(job.key) as Map<String, dynamic>;
      if (job.cacheEpoch != _cacheEpoch) args['_retainReadback'] = false;
      final result = (await nativeTextChannel.invokeMapMethod<String, Object?>('hardwareRaster', args))!;
      if (job.consumers == 0 ||
          result['generation'] != args['_metricsGeneration'] ||
          result['generation'] != nativeTextMetrics.generation) {
        job.completer.complete(null);
        return;
      }
      final bytes = result['png'] as Uint8List;
      if (job.cacheEpoch == _cacheEpoch && job.key.length <= _maxKeyCodeUnits) {
        _ready[job.key] = bytes;
        _bytes += bytes.length;
        _keyCodeUnits += job.key.length;
        while (_ready.length > 512 || _bytes > 16*1024*1024 ||
            _keyCodeUnits > _maxKeyCodeUnits) {
          final oldest = _ready.keys.first;
          _bytes -= _ready.remove(oldest)!.length;
          _keyCodeUnits -= oldest.length;
        }
      }
      job.completer.complete(bytes);
    } catch (error, stack) {
      if (job.consumers == 0) {
        job.completer.complete(null);
      } else {
        job.completer.completeError(error, stack);
      }
    } finally {
      if (identical(_pending[job.key], job)) _pending.remove(job.key);
      _active--;
      _scheduleDrain();
    }
  }
}

final _cache = _RasterCache();

bool _fitsRaster(int width, int height) {
  if (width > 8192 || height > 8192) return false;
  int capacity(int value) {
    var result = 16;
    while (result < value) { result *= 2; }
    return result;
  }
  return capacity(width) * capacity(height) <= 4194304;
}

class NativeTextRasterSurface extends StatefulWidget {
  final Map<String, Object?> props;
  final double dpr;
  final WidgetBuilder fallbackBuilder;
  const NativeTextRasterSurface({super.key, required this.props, required this.dpr, required this.fallbackBuilder});
  @override
  State<NativeTextRasterSurface> createState() => _NativeTextRasterSurfaceState();
}

class _RasterLabel {
  final String text;
  final TextDirection direction;
  const _RasterLabel(this.text, this.direction);
}

class _RasterFrame {
  final String key;
  final Uint8List bytes;
  final _RasterLabel label;
  final double dpr;
  const _RasterFrame(this.key, this.bytes, this.label, this.dpr);
}

class _NativeTextRasterSurfaceState extends State<NativeTextRasterSurface> {
  String? _key;
  double? _requestDpr;
  _RasterLease? _lease;
  Future<_RasterFrame?>? _frameFuture;
  _RasterLabel? _presentedLabel;
  _RasterFrame? _imageFrame, _failedFrame;
  Object? _decodeFailure;
  int _imageEpoch = 0;

  void _clearPresentation() {
    _presentedLabel = null;
    _imageFrame = null;
    _failedFrame = null;
    _decodeFailure = null;
  }

  Widget _decodeError(BuildContext context, Object error, StackTrace? stack) {
    _failedFrame = _imageFrame;
    _decodeFailure = error;
    final failed = _failedFrame;
    if (failed != null) {
      _cache.discard(failed.key, failed.bytes);
      PaintingBinding.instance.imageCache.evict(MemoryImage(failed.bytes, scale: failed.dpr));
    }
    _presentedLabel = null;
    Error.throwWithStackTrace(error, stack ?? StackTrace.current);
  }
  void _release() {
    _lease?.release();
    _lease = null;
    _key = null;
    _requestDpr = null;
    _frameFuture = null;
  }
  @override
  void dispose() {
    _release();
    _clearPresentation();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context,constraints) {
      final width = (constraints.maxWidth*widget.dpr).round();
      final height = (constraints.maxHeight*widget.dpr).round();
      if (width <= 0 || height <= 0) {
        _release();
        _clearPresentation();
        return const SizedBox.expand();
      }
      if (!_fitsRaster(width, height)) {
        _release();
        _clearPresentation();
        return widget.fallbackBuilder(context);
      }
      final args = {...widget.props, 'rasterWidthPx':width, 'rasterHeightPx':height};
      final key = jsonEncode(args);
      if (key != _key || widget.dpr != _requestDpr) {
        _release();
        _key = key;
        final dpr = widget.dpr;
        _requestDpr = dpr;
        _lease = _cache.obtain(key);
        final label = _RasterLabel(widget.props['text'] as String, Directionality.of(context));
        _frameFuture = _lease!.future.then((bytes) => bytes == null ? null : _RasterFrame(key, bytes, label, dpr));
      }
      return FutureBuilder<_RasterFrame?>(future:_frameFuture!,builder:(context,snapshot) {
        if (snapshot.hasError) {
          _clearPresentation();
          throw snapshot.error!;
        }
        final data = snapshot.data;
        if (data == null) {
          _clearPresentation();
          return const SizedBox.expand();
        }
        if (identical(_failedFrame, data)) {
          return ErrorWidget(_decodeFailure!);
        }
        if (_failedFrame != null) {
          _failedFrame = null;
          _decodeFailure = null;
          _imageEpoch++;
        }
        _imageFrame = data;
        return Image.memory(data.bytes,key:ValueKey(_imageEpoch),scale:data.dpr,fit:BoxFit.none,
          alignment:Alignment.topLeft,filterQuality:FilterQuality.none,
          excludeFromSemantics:true,isAntiAlias:false,gaplessPlayback:true,
          errorBuilder:_decodeError,
          frameBuilder:(context,child,frame,synchronous) {
            if (frame != null) _presentedLabel = data.label;
            return Semantics(label:_presentedLabel?.text,
              textDirection:_presentedLabel?.direction,child:child);
          });
      });
    });
}
