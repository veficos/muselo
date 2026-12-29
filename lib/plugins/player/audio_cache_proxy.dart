import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

/// 边下边播的本地回环 HTTP 代理（mpv 引擎使用）。
///
/// mpv 自带的磁盘缓存每次都新建随机文件、用完即删，不能当「播放缓存」用；所以开启缓存时，联网歌曲让 mpv
/// 改读 `http://127.0.0.1:<port>/<id>`：
///
/// * 会话一打开就用一条连接全速把整首歌下载到 `<缓存文件>.<id>.part`，不受 mpv 读取节奏限制（暂停或缓冲区已满时
///   也继续下载），下完后改名为缓存文件，下次直接按本地文件播放；
/// * mpv 的请求（含 Range）从已下载部分读取，读到下载进度处等待新数据；拖动到离下载进度很远的位置、
///   读取文件尾部标签这类请求直接转发上游，不必等下载追上；
/// * 上游返回非 2xx 或连接失败时，把状态码 / 错误回给 mpv，并记在 [AudioCacheSession.lastHttpStatus]、
///   [AudioCacheSession.upstreamError]，由播放器改为直连或刷新链接；下载不完整时删除 `.part`；
/// * 换曲时调用该歌曲会话的 [AudioCacheSession.close]，未完成的下载一并丢弃。
class AudioCacheProxy {
  HttpServer? _server;
  Future<HttpServer>? _starting;
  final Map<String, AudioCacheSession> _sessions = {};
  int _nextId = 0;

  /// 懒启动监听在随机端口上的回环服务器；并发调用共享同一次启动，失败后下次重试。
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

  /// 为 [upstream] 打开一个缓存会话并立即开始后台下载；让 mpv 打开返回的 [AudioCacheSession.uri]。
  /// 下载完成并改名为 [target] 后回调 [onCached]。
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
    session._start();
    return session;
  }

  /// 关闭全部会话并停止服务器。
  Future<void> close() async {
    for (final s in _sessions.values.toList()) {
      await s.close();
    }
    _sessions.clear();
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  /// 按路径中的会话 id 分派请求；会话不存在或已关闭时回 404。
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

/// 一首歌的缓存会话：后台下载整首歌，同时为 mpv 的请求提供数据。
class AudioCacheSession {
  AudioCacheSession._(this._proxy, this._id, this.uri, this.upstream, this.headers, this.target, this.onCached)
      : _part = File('${target.path}.$_id.part');

  final AudioCacheProxy _proxy;
  final String _id;

  /// mpv 打开的本地地址。
  final Uri uri;
  final Uri upstream;
  final Map<String, String> headers;
  final File target;
  final void Function(File file) onCached;

  /// 请求位置超出下载进度不到这么多字节时等下载追上，再远就直接向上游取这一段。
  static const _waitAhead = 1024 * 1024;
  /// 每次从本地文件读出并发给 mpv 的最大字节数。
  static const _readChunk = 256 * 1024;

  final File _part;
  late final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 30)
    ..autoUncompress = false
    ..userAgent = headers['User-Agent'];
  bool _closed = false;

  /// 上游最近一次失败的 HTTP 状态码（如链接过期的 403/410），供上层报错或刷新链接。
  int? lastHttpStatus;

  /// 连接上游时的异常（TLS 握手或证书校验失败、跳转出错、超时等）。mpv 直连时 FFmpeg 不校验证书、
  /// 跳转处理也不同，同一个地址常常能直接播放，所以播放器据此改为直连。
  String? upstreamError;

  // ---- 后台下载状态 ----
  // _ready：拿到上游成功响应、开始写 .part 时完成（失败时以错误完成）；
  // _progress：每写入一块数据（或状态变化）就完成并换新，等待新数据的读取方 await 它。
  // _total 为 -1 表示上游未给出长度；_readers 为正在读取本地文件的连接数。
  final Completer<void> _ready = Completer<void>();
  Completer<void> _progress = Completer<void>();
  bool _downloading = false;
  bool _complete = false;

  /// 整首歌是否已下载完。
  bool get complete => _complete;
  bool _renamed = false;
  bool _failed = false;
  int _downloaded = 0;
  int _total = -1;
  String? _contentType;
  int _readers = 0;

  File get _file => _renamed ? target : _part;

  /// 关闭会话：断开上游连接，唤醒等待中的读取方，并按下载状态改名或删除 `.part`。
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _proxy._sessions.remove(_id);
    _client.close(force: true);
    _notify();
    _finalize();
  }

  void _notify() {
    final p = _progress;
    _progress = Completer<void>();
    if (!p.isCompleted) p.complete();
  }

  void _fail() {
    _failed = true;
    if (!_ready.isCompleted) _ready.completeError(StateError('upstream failed'));
    _notify();
  }

  /// 下载完成且没有连接还在读 `.part` 时，改名为缓存文件（Windows 上无法改名正被打开的文件）；
  /// 未下完（且下载已停止）时删除 `.part`。仍有读取方或下载中时什么也不做，等它们结束后再调用。
  void _finalize() {
    if (_readers > 0 || _downloading) return;
    if (_complete && !_renamed) {
      try {
        _part.renameSync(target.path);
        _renamed = true;
        onCached(target);
      } catch (_) {}
    } else if (!_complete) {
      try {
        if (_part.existsSync()) _part.deleteSync();
      } catch (_) {}
    }
  }

  void _start() {
    _ready.future.catchError((Object _) {});
    unawaited(_download());
  }

  Future<HttpClientResponse> _request(String method, String? range) async {
    final req = await _client.openUrl(method, upstream).timeout(const Duration(seconds: 20));
    headers.forEach((k, v) {
      if (k.toLowerCase() != 'user-agent') req.headers.set(k, v);
    });
    if (range != null) req.headers.set(HttpHeaders.rangeHeader, range);
    return req.close().timeout(const Duration(seconds: 20));
  }

  Future<void> _download() async {
    _downloading = true;
    RandomAccessFile? out;
    try {
      final resp = await _request('GET', null);
      final status = resp.statusCode;
      var total = resp.contentLength;
      if (status == 206) {
        // 个别服务器对普通 GET 也回 206：只接受从 0 开始到结尾的完整范围，否则按失败处理。
        final m = RegExp(r'bytes 0-(\d+)/(\d+)').firstMatch(resp.headers.value(HttpHeaders.contentRangeHeader) ?? '');
        total = m == null ? -2 : int.parse(m.group(2)!);
        if (m == null || int.parse(m.group(1)!) + 1 != total) total = -2;
      }
      if ((status != 200 && status != 206) || total == -2) {
        if (status >= 400) lastHttpStatus = status;
        unawaited(resp.drain<void>().catchError((Object _) {}));
        _fail();
        return;
      }
      _total = total;
      _contentType = resp.headers.value(HttpHeaders.contentTypeHeader);
      await _part.parent.create(recursive: true);
      out = await _part.open(mode: FileMode.write);
      _ready.complete();
      await for (final chunk in resp.timeout(const Duration(seconds: 30))) {
        if (_closed) break;
        await out.writeFrom(chunk);
        _downloaded += chunk.length;
        _notify();
      }
      await out.close();
      out = null;
      if (!_closed && _downloaded > 0 && (_total < 0 || _downloaded == _total)) {
        _complete = true;
        _notify();
      } else if (!_closed) {
        _fail();
      }
    } catch (e) {
      if (!_closed) upstreamError ??= e.toString();
      _fail();
    } finally {
      await out?.close().catchError((Object _) => out!);
      _downloading = false;
      _finalize();
    }
  }

  /// 解析 `bytes=start-[end]` 形式的 Range 头。
  static (int, int?)? _parseRange(String? range) {
    if (range == null) return null;
    final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range);
    if (m == null) return null;
    return (int.parse(m.group(1)!), m.group(2)!.isEmpty ? null : int.parse(m.group(2)!));
  }

  /// 响应 mpv 的一次请求：能从本地（已下载或即将下载到）的部分提供就本地读，否则转发上游。
  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    final range = request.headers.value(HttpHeaders.rangeHeader);
    final parsed = _parseRange(range);
    final start = parsed?.$1 ?? 0;
    if (request.method != 'GET' && request.method != 'HEAD') return _forward(request, range);
    try {
      await _ready.future.timeout(const Duration(seconds: 25));
    } catch (_) {
      // 等待超时但下载仍在连接中：这次请求直接转发上游；
      // 下载已失败：把上游状态码（如链接过期）或 502 回给 mpv，由播放器决定直连还是刷新链接。
      if (!_failed && !_closed) return _forward(request, range);
      response.statusCode = lastHttpStatus ?? HttpStatus.badGateway;
      await response.close().catchError((Object _) => response);
      return;
    }
    final total = _total;
    if (total >= 0 && start >= total) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
      await response.close().catchError((Object _) => response);
      return;
    }
    final local = _complete || (!_failed && start <= _downloaded + _waitAhead && (start == 0 || total >= 0));
    if (!local) return _forward(request, range);

    final end = total < 0 ? null : math.min(parsed?.$2 ?? total - 1, total - 1);
    if (parsed != null && total >= 0) {
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
      response.contentLength = end! - start + 1;
    } else {
      response.statusCode = HttpStatus.ok;
      if (total >= 0) response.contentLength = total;
    }
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    final type = _contentType;
    if (type != null) response.headers.set(HttpHeaders.contentTypeHeader, type);
    if (request.method == 'HEAD') {
      await response.close().catchError((Object _) => response);
      return;
    }

    _readers++;
    RandomAccessFile? file;
    try {
      var pos = start;
      final limit = end == null ? null : end + 1;
      while (limit == null || pos < limit) {
        if (_closed) throw StateError('closed');
        final available = _downloaded;
        if (pos < available) {
          file ??= await _file.open();
          await file.setPosition(pos);
          var n = math.min(available - pos, _readChunk);
          if (limit != null) n = math.min(n, limit - pos);
          final bytes = await file.read(n);
          if (bytes.isEmpty) throw StateError('short read');
          response.add(bytes);
          await response.flush();
          pos += bytes.length;
        } else if (_complete) {
          break;
        } else if (_failed) {
          // 后台下载中途断了：这条连接改为向上游续传剩余部分，播放不中断（这首歌不再落盘）。
          await _resume(response, pos, limit);
          break;
        } else {
          await _progress.future;
        }
      }
      await response.close();
    } catch (_) {
      try {
        await response.close();
      } catch (_) {}
    } finally {
      await file?.close().catchError((Object _) => file!);
      _readers--;
      _finalize();
    }
  }

  /// 从上游以 Range 续传 [pos] 起的数据并写入 [response]；上游不返回 206 时抛错。
  Future<void> _resume(HttpResponse response, int pos, int? limit) async {
    final rest = await _request('GET', 'bytes=$pos-${limit == null ? '' : limit - 1}');
    if (rest.statusCode != HttpStatus.partialContent) {
      if (rest.statusCode >= 400) lastHttpStatus = rest.statusCode;
      unawaited(rest.drain<void>().catchError((Object _) {}));
      throw StateError('resume HTTP ${rest.statusCode}');
    }
    await response.addStream(rest.timeout(const Duration(seconds: 30)));
  }

  /// 把这次请求直接转发给上游（不落盘），透传状态码与关键响应头；失败时回 502。
  Future<void> _forward(HttpRequest request, String? range) async {
    final response = request.response;
    try {
      final upstreamResponse = await _request(request.method, range);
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
      await response.addStream(upstreamResponse.timeout(const Duration(seconds: 30)));
      await response.close();
    } catch (e) {
      if (!_closed) upstreamError ??= e.toString();
      try {
        response.statusCode = HttpStatus.badGateway;
      } catch (_) {}
      await response.close().catchError((Object _) => response);
    }
  }
}
