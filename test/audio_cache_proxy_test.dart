import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/plugins/player/audio_cache_proxy.dart';

/// 模拟音频服务器：支持 Range，可指定状态码、限速、中途断开。
class _Upstream {
  _Upstream(this.data);
  final Uint8List data;
  late HttpServer server;
  int status = 200;

  /// 整首下载时，发出这么多字节后断开连接（模拟网络中断）。
  int? dropAfter;
  final List<String?> ranges = [];

  Uri get uri => Uri.parse('http://127.0.0.1:${server.port}/song.mp3');

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final range = req.headers.value(HttpHeaders.rangeHeader);
      ranges.add(range);
      final res = req.response;
      if (status != 200) {
        res.statusCode = status;
        await res.close();
        return;
      }
      var start = 0, end = data.length - 1;
      final m = range == null ? null : RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range);
      if (m != null) {
        start = int.parse(m.group(1)!);
        if (m.group(2)!.isNotEmpty) end = int.parse(m.group(2)!);
        res.statusCode = 206;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/${data.length}');
      }
      res.headers.contentType = ContentType('audio', 'mpeg');
      res.contentLength = end - start + 1;
      final drop = m == null ? dropAfter : null;
      if (drop != null) {
        res.add(data.sublist(0, drop));
        await res.flush();
        // 声明的长度没发完就关闭：服务器端报错并断开连接。
        await res.close().catchError((Object _) {});
        return;
      }
      for (var p = start; p <= end; p += 64 * 1024) {
        res.add(data.sublist(p, (p + 64 * 1024).clamp(0, end + 1)));
        await res.flush();
      }
      await res.close();
    });
  }
}

Future<(int, Uint8List)> _get(Uri uri, [String? range]) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(uri);
    if (range != null) req.headers.set(HttpHeaders.rangeHeader, range);
    final res = await req.close();
    final b = BytesBuilder();
    await for (final c in res) {
      b.add(c);
    }
    return (res.statusCode, b.takeBytes());
  } finally {
    client.close(force: true);
  }
}

void main() {
  late Directory dir;
  late AudioCacheProxy proxy;
  final data = Uint8List.fromList(List.generate(3 * 1024 * 1024 + 123, (i) => (i * 31 + 7) & 0xff));

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('proxy_test');
    proxy = AudioCacheProxy();
  });
  tearDown(() async {
    await proxy.close();
    await dir.delete(recursive: true);
  });

  test('downloads in background, serves ranges, caches the file', () async {
    final up = _Upstream(data);
    await up.start();
    final target = File('${dir.path}/song.mp3');
    final cached = Completer<File>();
    final session = await proxy.open(up.uri, headers: {'User-Agent': 'ua'}, target: target, onCached: cached.complete);

    final (s1, head) = await _get(session.uri, 'bytes=0-99');
    expect(s1, 206);
    expect(head, data.sublist(0, 100));
    final (s2, mid) = await _get(session.uri, 'bytes=1000-');
    expect(s2, 206);
    expect(mid, data.sublist(1000));
    // 文件尾：离下载进度很远时直接转发上游，结果一样。
    final (s3, tail) = await _get(session.uri, 'bytes=${data.length - 128}-');
    expect(s3, 206);
    expect(tail, data.sublist(data.length - 128));

    final file = await cached.future.timeout(const Duration(seconds: 10));
    expect(file.path, target.path);
    expect(await target.readAsBytes(), data);
    expect(dir.listSync().where((f) => f.path.endsWith('.part')), isEmpty);
    // 下完后整首读取。
    final (s4, all) = await _get(session.uri);
    expect(s4, 200);
    expect(all, data);
    await up.server.close(force: true);
  });

  test('passes upstream error status to the player and records it', () async {
    final up = _Upstream(data)..status = 403;
    await up.start();
    final session = await proxy.open(up.uri, headers: const {}, target: File('${dir.path}/x.mp3'), onCached: (_) {});
    final (status, _) = await _get(session.uri);
    expect(status, 403);
    expect(session.lastHttpStatus, 403);
    await up.server.close(force: true);
  });

  test('resumes from upstream when the background download breaks', () async {
    final up = _Upstream(data)..dropAfter = 512 * 1024;
    await up.start();
    final target = File('${dir.path}/y.mp3');
    var cached = false;
    final session = await proxy.open(up.uri, headers: const {}, target: target, onCached: (_) => cached = true);
    final (status, body) = await _get(session.uri);
    expect(status, 200);
    expect(body, data);
    await session.close();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(cached, isFalse);
    expect(target.existsSync(), isFalse);
    expect(dir.listSync(), isEmpty);
    await up.server.close(force: true);
  });
}
