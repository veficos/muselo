import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../utils/log.dart';
import 'accounts.dart';
import 'drive.dart';
import 'models.dart';
import 'providers.dart';

/// 网盘歌曲的本机回环中转服务（单例）。
///
/// 播放器请求 `http://127.0.0.1:<port>/c/<账号>/<base64url 文件id>/<文件名>`，这里按需取得并缓存网盘下载地址，
/// 带上该网盘要求的请求头和 Range 转发给上游；上游返回 401/403/404/410 时视为地址过期，重新获取一次。
/// 中转地址本身固定不变，所以播放缓存能按地址命中。
///
/// 网络共享（[CloudStreamDrive]：SMB、NFS、FTP）没有 HTTP 地址，由这里按 Range 直接读取文件内容返回。
class CloudRelay {
  CloudRelay._();
  static final instance = CloudRelay._();

  /// 优先绑定的固定端口，使中转地址在应用重启后保持不变；被占用时退回随机端口。
  static const _preferredPort = 47219;

  HttpServer? _server;
  Future<HttpServer>? _starting;
  /// 下载地址缓存，键为 `账号\n文件id`。
  final Map<String, CloudLink> _links = {};

  Future<HttpServer> _ensure() {
    final s = _server;
    if (s != null) return Future.value(s);
    return _starting ??= () async {
      HttpServer server;
      try {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, _preferredPort);
      } on SocketException {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      }
      server.listen((r) => unawaited(_serve(r)), onError: (Object _) {});
      _server = server;
      return server;
    }().whenComplete(() => _starting = null);
  }

  /// 返回文件的中转地址，必要时先启动服务。[name] 只用于地址末尾，便于播放器识别格式。
  Future<String> urlFor(String accountId, String fileId, String name) async {
    final server = await _ensure();
    final id = base64Url.encode(utf8.encode(fileId)).replaceAll('=', '');
    return 'http://127.0.0.1:${server.port}/c/${Uri.encodeComponent(accountId)}/$id/${Uri.encodeComponent(name)}';
  }

  /// 启动中转服务，已启动时直接返回。有媒体服务器账号时在应用启动后调用，保证歌单里保存的封面地址可用。
  Future<void> start() => _ensure();

  /// 同步返回媒体服务器封面的中转地址，供直接写入歌曲信息。
  ///
  /// 服务未启动时按固定端口生成地址并在后台启动。若固定端口被占用，地址在重启后会失效，
  /// 列表封面随之不显示，但不影响播放。
  String coverUrl(String accountId, String coverId) {
    final port = _server?.port ?? _preferredPort;
    if (_server == null) unawaited(_ensure().then((_) {}, onError: (Object _) {}));
    final id = base64Url.encode(utf8.encode(coverId)).replaceAll('=', '');
    return 'http://127.0.0.1:$port/c/${Uri.encodeComponent(accountId)}/$id/cover.jpg';
  }

  /// 取得文件的下载地址并缓存；[fresh] 为 true 时忽略缓存。
  ///
  /// 网盘没给过期时间的按 10 分钟处理；缓存超过 200 条时整体清空。
  Future<CloudLink> link(String accountId, String fileId, {bool fresh = false}) async {
    final key = '$accountId\n$fileId';
    final cached = _links[key];
    if (!fresh && cached != null && (cached.expires == null || cached.expires!.isAfter(DateTime.now()))) return cached;
    await initCloudAccounts();
    final account = cloudAccountById(accountId);
    if (account == null) throw const CloudException('account not found');
    final drive = cloudDriveFor(account);
    if (drive == null) throw const CloudException('unknown drive');
    final l = await drive.link(fileId);
    final withExpiry = CloudLink(l.url, headers: l.headers, expires: l.expires ?? DateTime.now().add(const Duration(minutes: 10)));
    if (_links.length > 200) _links.clear();
    _links[key] = withExpiry;
    return withExpiry;
  }

  /// 处理一次中转请求：流式网盘直接读文件，其余转发到上游下载地址（最多因地址过期重试一次）。
  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    final seg = request.uri.pathSegments;
    if (seg.length < 3 || seg[0] != 'c') {
      response.statusCode = HttpStatus.notFound;
      await response.close().catchError((Object _) => response);
      return;
    }
    final accountId = seg[1];
    String fileId;
    try {
      fileId = utf8.decode(base64Url.decode(base64Url.normalize(seg[2])));
    } on FormatException {
      response.statusCode = HttpStatus.badRequest;
      await response.close().catchError((Object _) => response);
      return;
    }
    final range = request.headers.value(HttpHeaders.rangeHeader);
    final CloudDrive? streamDrive;
    try {
      streamDrive = await _streamDrive(accountId);
    } catch (error) {
      log.warn('[网盘] 中转失败：$error');
      response.statusCode = error is CloudAuthExpired ? HttpStatus.unauthorized : HttpStatus.badGateway;
      await response.close().catchError((Object _) => response);
      return;
    }
    if (streamDrive is CloudStreamDrive) {
      await _serveStream(request, streamDrive, fileId, range);
      return;
    }
    HttpClient? client;
    try {
      HttpClientResponse? upstream;
      for (var attempt = 0; attempt < 2; attempt++) {
        final l = await link(accountId, fileId, fresh: attempt > 0);
        client?.close(force: true);
        client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 20)
          // 原样转发上游字节，Content-Length/Range 才能对得上
          ..autoUncompress = false;
        final req = await client.openUrl(request.method == 'HEAD' ? 'HEAD' : 'GET', Uri.parse(l.url)).timeout(const Duration(seconds: 20));
        l.headers.forEach((k, v) => req.headers.set(k, v, preserveHeaderCase: true));
        if (range != null) req.headers.set(HttpHeaders.rangeHeader, range);
        upstream = await req.close().timeout(const Duration(seconds: 20));
        const stale = {401, 403, 404, 410};
        if (attempt == 0 && stale.contains(upstream.statusCode)) {
          await upstream.drain<void>().catchError((Object _) {});
          continue;
        }
        break;
      }
      final up = upstream!;
      response.statusCode = up.statusCode;
      for (final h in const [
        HttpHeaders.contentTypeHeader,
        HttpHeaders.contentLengthHeader,
        HttpHeaders.contentRangeHeader,
        HttpHeaders.acceptRangesHeader,
        HttpHeaders.contentEncodingHeader,
      ]) {
        final v = up.headers.value(h);
        if (v != null) response.headers.set(h, v);
      }
      if (up.statusCode >= 400) log.warn('[网盘] 播放地址 HTTP ${up.statusCode}');
      await response.addStream(up);
      await response.close();
    } catch (error) {
      log.warn('[网盘] 中转失败：$error');
      try {
        response.statusCode = error is CloudAuthExpired ? HttpStatus.unauthorized : HttpStatus.badGateway;
        await response.close();
      } catch (_) {}
    } finally {
      client?.close();
    }
  }

  /// 账号对应的网盘若是 [CloudStreamDrive] 则返回它，否则返回 null；账号不存在时抛异常。
  Future<CloudDrive?> _streamDrive(String accountId) async {
    await initCloudAccounts();
    final account = cloudAccountById(accountId);
    if (account == null) throw const CloudException('account not found');
    final drive = cloudDriveFor(account);
    return drive is CloudStreamDrive ? drive : null;
  }

  /// 解析单个 Range（`bytes=a-b`、`bytes=a-`、`bytes=-n`），返回半开区间 [start, end)。
  ///
  /// 没有或无法识别的 Range 按整个文件处理；区间无法满足（起点越界、`-0`）时返回 null，对应 416。
  static (int, int)? parseRange(String? value, int size) {
    if (value == null) return (0, size);
    final m = RegExp(r'^\s*bytes\s*=\s*(\d*)\s*-\s*(\d*)\s*$').firstMatch(value);
    if (m == null) return (0, size);
    final a = m.group(1)!, b = m.group(2)!;
    if (a.isEmpty) {
      if (b.isEmpty) return (0, size);
      final n = int.parse(b);
      if (n == 0) return null;
      return (size - n < 0 ? 0 : size - n, size);
    }
    final start = int.parse(a);
    // 末位小于起点的区间按规范视为无效，忽略 Range 返回整个文件
    if (b.isNotEmpty && int.parse(b) < start) return (0, size);
    if (start >= size) return null;
    final end = b.isEmpty ? size : int.parse(b) + 1;
    return (start, end > size ? size : end);
  }

  /// 按扩展名推断 Content-Type。
  static String _contentType(String name) {
    final dot = name.lastIndexOf('.');
    return switch (dot < 0 ? '' : name.substring(dot + 1).toLowerCase()) {
      'mp3' => 'audio/mpeg',
      'flac' => 'audio/flac',
      'm4a' || 'mp4' || 'alac' => 'audio/mp4',
      'aac' => 'audio/aac',
      'ogg' || 'oga' || 'opus' => 'audio/ogg',
      'wav' => 'audio/wav',
      'lrc' || 'txt' => 'text/plain; charset=utf-8',
      _ => 'application/octet-stream',
    };
  }

  /// 直接读取网络共享上的文件并响应 Range 请求，结束后关闭底层连接。
  Future<void> _serveStream(HttpRequest request, CloudStreamDrive drive, String fileId, String? range) async {
    final response = request.response;
    CloudStream? file;
    try {
      file = await drive.open(fileId);
      final size = file.size;
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      response.headers.set(HttpHeaders.contentTypeHeader, _contentType(fileId));
      final r = parseRange(range, size);
      if (r == null) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
        await response.close();
        return;
      }
      final (start, end) = r;
      response.statusCode = range == null ? HttpStatus.ok : HttpStatus.partialContent;
      if (range != null) response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-${end - 1}/$size');
      response.contentLength = end - start;
      if (request.method != 'HEAD' && end > start) await response.addStream(file.read(start, end));
      await response.close();
    } catch (error) {
      log.warn('[网络存储] 中转失败：$error');
      try {
        response.statusCode = error is CloudAuthExpired ? HttpStatus.unauthorized : HttpStatus.badGateway;
        await response.close();
      } catch (_) {
        // 已经开始发送正文时无法再改状态码，只能直接断开
        try {
          await response.close();
        } catch (_) {}
      }
    } finally {
      await file?.close().catchError((Object _) {});
    }
  }
}

/// 存在媒体服务器账号时启动中转服务。歌单里媒体服务器歌曲的封面地址指向中转，必须在显示列表前可用。
Future<void> startCloudRelayForMediaServers() async {
  await initCloudAccounts();
  final media = {for (final p in mediaServerProviders) p.id};
  if (cloudAccounts.value.any((a) => media.contains(a.provider))) await CloudRelay.instance.start();
}
