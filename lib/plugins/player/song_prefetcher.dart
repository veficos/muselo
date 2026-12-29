import 'dart:async';
import 'dart:io';

/// 一首待预缓冲的歌：播放地址与请求头（与播放时 mpv 发出的一致）。
typedef PrefetchItem = ({String url, Map<String, String> headers});

/// 预缓冲：在后台把接下来要播的歌整首下载进歌曲缓存，轮到它时直接按本地文件播放。
///
/// 缓存文件名与播放时相同（由 [cacheFile] 按地址算出），下载先写 `<缓存文件>.prefetch.part`，完整后改名。
/// 一次只下载一首，按 [sync] 给出的顺序（先下一首、再下下首），不和正在播放的歌抢带宽。
/// 已缓存的跳过；下载失败的地址本次运行不再重试（多为链接过期或该网站不允许，播放时会重新取链接）。
class SongPrefetcher {
  SongPrefetcher({required this.cacheFile, required this.enabled, required this.onCached, this.log});

  final File Function(String url) cacheFile;

  /// 歌曲缓存是否开启；关闭时不预缓冲。
  final bool Function() enabled;

  /// 一首歌下载完成后调用（用于按上限清理缓存）。
  final void Function() onCached;

  /// 记录开始、完成与失败（写播放日志）。
  final void Function(String message)? log;

  List<PrefetchItem> _wanted = const [];
  _PrefetchJob? _job;
  final Set<String> _failed = {};

  /// 设定需要预缓冲的歌（按优先顺序）。正在下载但已不在其中的会被取消。
  void sync(List<PrefetchItem> items) {
    _wanted = [
      for (final i in items)
        if (i.url.startsWith('http://') || i.url.startsWith('https://')) i,
    ];
    final job = _job;
    if (job != null && !_wanted.any((w) => w.url == job.url)) job.cancel();
    _pump();
  }

  /// 取消全部预缓冲。
  void cancelAll() {
    _wanted = const [];
    _job?.cancel();
  }

  void _pump() {
    if (_job != null || !enabled()) return;
    for (final item in _wanted) {
      if (_failed.contains(item.url)) continue;
      final target = cacheFile(item.url);
      if (target.existsSync()) continue;
      final job = _job = _PrefetchJob(item, target);
      final host = Uri.tryParse(item.url)?.host ?? '';
      log?.call('预缓冲开始 $host');
      job.run().then((ok) {
        if (identical(_job, job)) _job = null;
        if (ok) {
          log?.call('预缓冲完成 ${target.uri.pathSegments.last}');
          onCached();
        } else if (job.canceled) {
          log?.call('预缓冲取消 $host');
        } else {
          log?.call('预缓冲失败 $host');
          _failed.add(item.url);
        }
        _pump();
      });
      return;
    }
  }
}

class _PrefetchJob {
  _PrefetchJob(this.item, this.target);

  final PrefetchItem item;
  final File target;
  bool canceled = false;
  HttpClient? _client;

  String get url => item.url;

  void cancel() {
    canceled = true;
    _client?.close(force: true);
  }

  /// 下载整首歌；成功并改名为缓存文件时返回 true。
  Future<bool> run() async {
    final part = File('${target.path}.prefetch.part');
    final client = _client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 30)
      ..autoUncompress = false
      ..userAgent = item.headers['User-Agent'];
    IOSink? out;
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 20));
      item.headers.forEach((k, v) {
        if (k.toLowerCase() != 'user-agent') req.headers.set(k, v);
      });
      final resp = await req.close().timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        unawaited(resp.drain<void>().catchError((Object _) {}));
        return false;
      }
      final total = resp.contentLength;
      await part.parent.create(recursive: true);
      out = part.openWrite();
      var received = 0;
      await for (final chunk in resp.timeout(const Duration(seconds: 30))) {
        if (canceled) break;
        out.add(chunk);
        received += chunk.length;
      }
      await out.close();
      out = null;
      if (canceled || received == 0 || (total >= 0 && received != total)) {
        _delete(part);
        return false;
      }
      // 播放时已经边下边播缓存好了：丢掉这份。
      if (target.existsSync()) {
        _delete(part);
        return false;
      }
      await part.rename(target.path);
      return true;
    } catch (_) {
      await out?.close().catchError((Object _) => out!);
      _delete(part);
      return false;
    } finally {
      client.close(force: true);
    }
  }

  static void _delete(File f) {
    try {
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}
