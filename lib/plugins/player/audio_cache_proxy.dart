import 'dart:async';
import 'dart:io';

/// 边播边缓存的本地回环代理（Android 与 iOS 共用）。
///
/// mpv 自己的磁盘缓存每次都新建随机文件、用完即删，不能当「播放缓存」用；所以联网歌曲在开了缓存时
/// 让 mpv 读 `http://127.0.0.1:<port>/<id>`，这里转发上游请求（带原请求头与 Range），把从 0 开始的
/// 完整响应同时写进 `<缓存文件>.part`，收齐后改名为缓存文件，下次直接按本地文件播放。
///
/// * 带偏移的 Range 请求（读文件尾的标签、拖动到未下载的位置）只转发不落盘；只缓存从 0 开始完整读完
///   的那条连接，不拼接分段，避免缓存出坏文件；
/// * 上游非 2xx、读不完整或连接中断时删除 `.part`，不留下残缺缓存；
/// * 一首歌的会话在换曲时 [AudioCacheSession.close]，未完成的写入一并丢弃。
class AudioCacheProxy {
  HttpServer? _server;
  Future<HttpServer>? _starting;
  final Map<String, AudioCacheSession> _sessions = {};
  int _nextId = 0;

  Future<HttpServer> _ensureServer() {
    final server = _server;
    if (server != null) return Future.value(server);
    return _starting ??= HttpServer.bind(InternetAddress.loopbackIPv4, 0).then((s) {
      _server = s;
      _starting = null;
      s.listen((request) => unawaited(_serve(request)), onError: (Object _) {});
      return s;
    }, onError: (Object e) {
      _starting = null;
      throw e;
    });
  }

  /// 为 [upstream] 打开一个缓存会话；mpv 打开返回的 [AudioCacheSession.uri]。
  Future<AudioCacheSession> open(
    Uri upstream, {
    required Map<String, String> headers,
    required File target,
    required void Function(File file) onCached,
  }) async {
    final server = await _ensureServer();
    final id = '${DateTime.now().microsecondsSinceEpoch}_${_nextId++}';
    final session = AudioCacheSession._(
      this,
      id,
      Uri.parse('http://127.0.0.1:${server.port}/$id'),
      upstream,
      headers,
      target,
      onCached,
    );
    _sessions[id] = session;
    return session;
  }

  Future<void> close() async {
    for (final s in _sessions.values.toList()) {
      await s.close();
    }
    _sessions.clear();
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _serve(HttpRequest request) async {
    final id = request.uri.pathSegments.isEmpty ? '' : request.uri.pathSegments.last;
    final session = _sessions[id];
    if (session == null || session._closed) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close().catchError((Object _) => request.response);
      return;
    }
    await session._serve(request);
  }
}

class AudioCacheSession {
  AudioCacheSession._(this._proxy, this._id, this.uri, this.upstream, this.headers, this.target, this.onCached);

  final AudioCacheProxy _proxy;
  final String _id;

  /// mpv 打开的本地地址。
  final Uri uri;
  final Uri upstream;
  final Map<String, String> headers;
  final File target;
  final void Function(File file) onCached;

  final Set<HttpClient> _clients = {};
  bool _closed = false;

  /// 正在写缓存（同一时刻只让一条从 0 开始的连接写 `.part`）。
  bool _writing = false;
  bool _done = false;

  /// 上游最近一次失败的 HTTP 状态码（链接过期 403/410 等），供上层报错。
  int? lastHttpStatus;

  /// 连接上游时的异常（TLS 握手或证书校验失败、跳转出错、超时等）。mpv 直连时 FFmpeg 不校验证书、
  /// 跳转处理也不同，同一个地址常常能直接播放，播放器据此改为直连。
  String? upstreamError;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _proxy._sessions.remove(_id);
    for (final c in _clients.toList()) {
      c.close(force: true);
    }
    _clients.clear();
  }

  static int? _rangeStart(String? range) {
    if (range == null) return null;
    final m = RegExp(r'bytes=(\d+)-').firstMatch(range);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    final range = request.headers.value(HttpHeaders.rangeHeader);
    final start = _rangeStart(range) ?? 0;
    // FFmpeg 打开 MP3 等格式时会先读文件尾（ID3v1）再回到开头：带偏移的请求只转发，
    // 从 0 开始的那条连接读完整个文件才落盘。拖到未下载的位置时这一次播放就不会留下缓存。
    final tee = !_done && !_writing && start == 0 && request.method == 'GET';
    if (tee) _writing = true;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..autoUncompress = false;
    final ua = headers['User-Agent'];
    if (ua != null) client.userAgent = ua;
    _clients.add(client);
    IOSink? sink;
    File? part;
    try {
      final upstreamRequest = await client.openUrl(request.method, upstream).timeout(const Duration(seconds: 20));
      headers.forEach((k, v) {
        if (k.toLowerCase() != 'user-agent') upstreamRequest.headers.set(k, v);
      });
      if (range != null) upstreamRequest.headers.set(HttpHeaders.rangeHeader, range);
      final upstreamResponse = await upstreamRequest.close().timeout(const Duration(seconds: 20));
      final status = upstreamResponse.statusCode;
      if (status >= 400) lastHttpStatus = status;
      response.statusCode = status;
      for (final name in const [
        HttpHeaders.contentTypeHeader,
        HttpHeaders.contentRangeHeader,
        HttpHeaders.acceptRangesHeader,
        HttpHeaders.lastModifiedHeader,
        HttpHeaders.etagHeader,
      ]) {
        final v = upstreamResponse.headers.value(name);
        if (v != null) response.headers.set(name, v);
      }
      final total = upstreamResponse.contentLength;
      if (total >= 0) response.contentLength = total;

      if (tee && (status == 200 || status == 206) && !_closed) {
        part = File('${target.path}.part');
        await part.parent.create(recursive: true);
        sink = part.openWrite();
      }
      var received = 0;
      final out = sink;
      await response.addStream(upstreamResponse.timeout(const Duration(seconds: 30)).map((chunk) {
        out?.add(chunk);
        received += chunk.length;
        return chunk;
      }));
      await response.close();

      if (sink != null) {
        await sink.close();
        sink = null;
        final complete = !_closed && received > 0 && (total < 0 || received == total);
        if (complete) {
          final file = await part!.rename(target.path);
          part = null;
          _done = true;
          onCached(file);
        }
      }
    } catch (e) {
      upstreamError ??= e.toString();
      try {
        response.statusCode = HttpStatus.badGateway;
      } catch (_) {}
      await response.close().catchError((Object _) => response);
    } finally {
      if (sink != null) await sink.close().catchError((Object _) {});
      if (part != null) {
        try {
          if (part.existsSync()) part.deleteSync();
        } catch (_) {}
      }
      if (tee) _writing = false;
      _clients.remove(client);
      client.close(force: true);
    }
  }
}
