import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/native_modules/file_system.dart' as file_system;
import '../../utils/android_file_uri.dart';

/// 请求网络图片时带的默认请求头，伪装成桌面浏览器，避免部分图床拒绝无 UA 请求。
const defaultHeaders = {
  'User-Agent':
      'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0.3497.100 Safari/537.36',
};

/// 把 url 转为 ImageProvider：支持 http(s)（[cache] 为 true 时走磁盘缓存）、content://、file://、绝对路径与
/// assets/ 前缀；其它格式返回 null。
ImageProvider? imageProviderOf(String? url, {bool cache = true}) {
  if (url == null || url.isEmpty) return null;
  if (url.startsWith('http://') || url.startsWith('https://')) {
    if (!cache) return NetworkImage(url, headers: defaultHeaders);
    return CachedNetworkImageProvider(url, headers: defaultHeaders);
  }
  if (url.startsWith('content://')) return _ContentUriImage(url);
  if (url.startsWith('file://'))
    return FileImage(File(androidFileUriPath(url)));
  if (url.startsWith('/')) return FileImage(File(url));
  if (url.startsWith('assets/')) return AssetImage(url);
  return null;
}

// 通过原生文件系统通道读取 Android content:// URI 的图片。
class _ContentUriImage extends ImageProvider<_ContentUriImage> {
  final String uri;
  const _ContentUriImage(this.uri);

  @override
  Future<_ContentUriImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _ContentUriImage key,
    ImageDecoderCallback decode,
  ) => _ContentUriImageStreamCompleter(
    codec: _load(decode),
    imageKey: key,
    scale: 1,
    debugLabel: uri,
  );

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await file_system.readBytes(uri);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is _ContentUriImage && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;
}

class _ContentUriImageStreamCompleter extends MultiFrameImageStreamCompleter {
  final _ContentUriImage imageKey;
  _ContentUriImageStreamCompleter({
    required super.codec,
    required super.scale,
    required this.imageKey,
    super.debugLabel,
  });

  @override
  void reportError({
    DiagnosticsNode? context,
    required Object exception,
    StackTrace? stack,
    InformationCollector? informationCollector,
    bool silent = false,
  }) {
    // 读取失败时从缓存移除，下次可重新加载；没有监听者时不上报，避免无人处理的错误刷日志。
    PaintingBinding.instance.imageCache.evict(imageKey);
    if (!hasListeners) return;
    super.reportError(
      context: context,
      exception: exception,
      stack: stack,
      informationCollector: informationCollector,
      silent: silent,
    );
  }
}

/// 图片缺省占位：浅色底 + 居中的音符图标，图标大小随宽度缩放。
class MuseloEmptyPic extends StatelessWidget {
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final BoxBorder? border;
  const MuseloEmptyPic({
    super.key,
    this.width,
    this.height,
    this.borderRadius,
    this.border,
  });
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Color.alphaBlend(theme.tokens.fill, theme.tokens.background.withValues(alpha: 1)),
        borderRadius: borderRadius ?? BorderRadius.circular(MuseloRadius.scaled(4)),
        border: border,
      ),
      child: width != null
          ? _content(theme, width!)
          : LayoutBuilder(
              builder: (context, c) =>
                  _content(theme, c.maxWidth.isFinite ? c.maxWidth : 50),
            ),
    );
  }

  Widget _content(MuseloTheme theme, double w) {
    return Center(child: Icon(CupertinoIcons.music_note, size: w * 0.32, color: theme.tokens.labelTertiary));
  }
}

/// 通用图片组件：支持圆角、边框、Hero 过渡；加载失败或 url 为空时显示 [MuseloEmptyPic]，并回调 [onError]（每个 url 一次）。
class MuseloImage extends StatefulWidget {
  final String? url;
  final bool cache;
  final BoxFit fit;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final BoxBorder? border;

  /// 占位图专用边框。原 RN 的 Image 会忽略 borderStyle，而失败时显示的 EmptyPic View 会使用它；
  /// 设置后占位图只用这个边框，不再套 [border]。
  final BoxBorder? placeholderBorder;
  final void Function(String url)? onError;

  /// 共享元素过渡的 tag（对应原 nativeID）。
  final String? heroTag;
  const MuseloImage({
    super.key,
    this.url,
    this.cache = true,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.borderRadius,
    this.border,
    this.placeholderBorder,
    this.onError,
    this.heroTag,
  });
  @override
  State<MuseloImage> createState() => _MuseloImageState();
}

class _MuseloImageState extends State<MuseloImage> {
  bool _isError = false;

  @override
  void didUpdateWidget(covariant MuseloImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _isError = false;
  }

  void _handleError() {
    if (_isError) return;
    // errorBuilder 在 build 期间调用，不能同步 setState。
    scheduleMicrotask(() {
      if (!mounted) return;
      setState(() => _isError = true);
      widget.onError?.call(widget.url ?? '');
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = imageProviderOf(widget.url, cache: widget.cache);
    Widget withBorder(Widget child) => widget.border == null
        ? child
        : Container(
            decoration: BoxDecoration(
              border: widget.border,
              borderRadius: widget.borderRadius,
            ),
            child: child,
          );
    Widget placeholder() {
      final child = MuseloEmptyPic(
        width: widget.width,
        height: widget.height,
        borderRadius: widget.borderRadius,
        border: widget.placeholderBorder,
      );
      return widget.placeholderBorder == null ? withBorder(child) : child;
    }

    Widget child;
    if (provider == null || _isError) {
      child = placeholder();
    } else {
      child = Image(
        key: ValueKey<ImageProvider>(provider),
        image: provider,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        gaplessPlayback: false,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (widget.borderRadius != null)
            child = ClipRRect(borderRadius: widget.borderRadius!, child: child);
          return withBorder(child);
        },
        errorBuilder: (context, error, stack) {
          _handleError();
          return placeholder();
        },
      );
    }
    if (widget.heroTag != null)
      child = Hero(tag: widget.heroTag!, child: child);
    return child;
  }
}

/// 解析图片的原始像素尺寸（对应原 getSize）；url 不可识别或加载失败时以错误结束。
Future<Size> getSize(String uri) {
  final provider = imageProviderOf(uri);
  if (provider == null) return Future.error(Exception('Invalid uri: $uri'));
  final completer = Completer<Size>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late ImageStreamListener l;
  l = ImageStreamListener(
    (info, _) {
      try {
        if (!completer.isCompleted)
          completer.complete(
            Size(info.image.width.toDouble(), info.image.height.toDouble()),
          );
      } finally {
        info.dispose();
        stream.removeListener(l);
      }
    },
    onError: (e, s) {
      if (!completer.isCompleted) completer.completeError(e, s);
      stream.removeListener(l);
    },
  );
  stream.addListener(l);
  return completer.future;
}
