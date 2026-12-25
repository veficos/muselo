import 'dart:async';
import 'dart:collection';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../config/legacy_values.dart' show legacyTruthy;
import '../../models/types.dart';
import '../../theme/theme.dart';
import '../../utils/index.dart' show toOldMusicInfo;
import '../../utils/local_media_metadata.dart' as metadata;
import '../../utils/music_sdk/index.dart' as music_sdk;
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import 'image.dart';

// 封面解析缓存（键见 _keyOf，'' 表示没有封面）、进行中的解析，以及限并发（最多 3 个）的任务队列。
// 列表快速滚动时，尚未开始就被移出屏幕的任务会被标记取消，不再真正去读取。
final _resolved = <String, String>{};
final _pending = <String, Future<String>>{};
final _queue = Queue<_Job>();
int _running = 0;
const _maxConcurrent = 3;

class _Job {
  final Future<String> Function() run;
  final Completer<String> completer = Completer<String>();
  bool cancelled = false;
  _Job(this.run);
}

String _keyOf(MusicInfo info) {
  final meta = info.meta;
  final songId = meta['songId'] ?? meta['filePath'] ?? info.id;
  return '${info.source}_$songId';
}

String? _directUrl(MusicInfo info) {
  final pic = info.meta['picUrl'];
  return legacyTruthy(pic) && pic is String ? pic : null;
}

void _pump() {
  while (_running < _maxConcurrent && _queue.isNotEmpty) {
    final job = _queue.removeFirst();
    if (job.cancelled) {
      job.completer.complete('');
      continue;
    }
    _running++;
    // 解析失败一律视为没有封面（''），不向上抛。
    job.run().then((v) => v, onError: (Object _) => '').then((url) {
      _running--;
      job.completer.complete(url);
      _pump();
    });
  }
}

Future<String> _readLocal(MusicInfo info) async {
  final path = info.meta['filePath'];
  if (path is! String || path.isEmpty) return '';
  var pic = await metadata.readPic(path);
  if (pic.startsWith('/')) pic = 'file://$pic';
  return pic;
}

Future<String> _readOnline(MusicInfo info) async {
  final sdk = music_sdk.musicSdk[info.source];
  if (sdk == null) return '';
  final url = await sdk.getPic(toOldMusicInfo(info));
  return url is String ? url : '';
}

/// 立即可用的封面地址：歌曲自带的或已解析过的；返回 null 表示还需要异步解析。
String? songArtworkCached(MusicInfo info) => _directUrl(info) ?? _resolved[_keyOf(info)];

// 排队解析一首歌的封面：本地歌读文件内嵌图片，在线歌调对应平台的 getPic；不支持的来源直接记为无封面。
_Job? _enqueue(MusicInfo info) {
  final key = _keyOf(info);
  if (_resolved.containsKey(key)) return null;
  final local = info.isLocal;
  if (!local && !onlineSources.contains(info.source)) {
    _resolved[key] = '';
    return null;
  }
  final job = _Job(() => local ? _readLocal(info) : _readOnline(info));
  _pending[key] = job.completer.future.then((url) {
    _pending.remove(key);
    if (!job.cancelled) _resolved[key] = url;
    return url;
  });
  _queue.add(job);
  _pump();
  return job;
}

/// 列表里的歌曲封面：先显示占位音符，异步解析到封面后淡入。本地歌读取内嵌图片，在线歌向平台查询，结果全局缓存。
/// 图片按实际显示像素解码，节省内存。
class SongArtwork extends StatefulWidget {
  final MusicInfo musicInfo;

  /// 边长，单位 pt，会按屏幕缩放。
  final double size;

  /// 是否正在播放：为 true 时封面上叠一层播放标记。
  final bool active;

  /// 直接指定边长（逻辑像素，不再缩放），优先于 [size]。
  final double? dimension;

  /// 为 false 时不裁圆角（拼贴封面里的小格由外层统一裁切）。
  final bool rounded;
  const SongArtwork({super.key, required this.musicInfo, this.size = 40, this.active = false, this.dimension, this.rounded = true});

  @override
  State<SongArtwork> createState() => _SongArtworkState();
}

class _SongArtworkState extends State<SongArtwork> {
  String? _url;
  _Job? _job;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant SongArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_keyOf(oldWidget.musicInfo) != _keyOf(widget.musicInfo) || _directUrl(oldWidget.musicInfo) != _directUrl(widget.musicInfo)) {
      _cancel();
      _resolve();
    }
  }

  void _resolve() {
    final info = widget.musicInfo;
    _url = songArtworkCached(info);
    if (_url != null) return;
    final key = _keyOf(info);
    final pending = _pending[key];
    if (pending == null) _job = _enqueue(info);
    final future = _pending[key];
    if (future == null) {
      _url = _resolved[key];
      return;
    }
    future.then((url) {
      if (!mounted || _keyOf(widget.musicInfo) != key) return;
      setState(() => _url = url);
    });
  }

  void _cancel() {
    final job = _job;
    _job = null;
    // 只取消还在排队的任务；已经在跑的让它跑完，结果仍可写入缓存给别的行用。
    if (job != null && !job.completer.isCompleted && _queue.contains(job)) job.cancelled = true;
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final d = widget.dimension ?? scaleSizeW(widget.size);
    final radius = widget.rounded ? BorderRadius.circular(MuseloRadius.scaled(d * 0.2)) : BorderRadius.zero;
    final shape = RoundedSuperellipseBorder(borderRadius: radius);
    final placeholder = DecoratedBox(
      decoration: ShapeDecoration(color: theme.tokens.fill, shape: shape),
      child: Center(child: Icon(CupertinoIcons.music_note, size: d * 0.46, color: theme.tokens.labelTertiary)),
    );
    final provider = imageProviderOf(_url);
    Widget art = placeholder;
    if (provider != null) {
      final px = (d * MediaQuery.devicePixelRatioOf(context)).round();
      art = Image(
        image: ResizeImage(provider, width: px, height: px, policy: ResizeImagePolicy.fit),
        width: d,
        height: d,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, sync) => AnimatedOpacity(
          opacity: sync || frame != null ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: child,
        ),
        errorBuilder: (context, error, stack) => placeholder,
      );
      art = Stack(fit: StackFit.expand, children: [placeholder, art]);
    }
    return SizedBox.square(
      dimension: d,
      child: ClipRSuperellipse(
        borderRadius: radius,
        child: Stack(fit: StackFit.expand, children: [
          art,
          if (widget.active)
            ColoredBox(
              color: context.theme.tokens.artworkScrim.withValues(alpha: context.theme.tokens.artworkScrim.a * 0.887),
              child: Center(child: Icon(CupertinoIcons.waveform, size: d * 0.5, color: context.theme.tokens.onArtwork)),
            ),
        ]),
      ),
    );
  }
}
