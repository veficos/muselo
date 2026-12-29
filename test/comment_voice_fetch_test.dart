import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/comment_voice.dart';

void main() {
  late HttpServer server;
  late Directory dir;
  var hits = 0;

  setUp(() async {
    hits = 0;
    dir = await Directory.systemTemp.createTemp('voice_test');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) {
      hits++;
      if (req.uri.path.endsWith('missing.m4a')) {
        req.response.statusCode = 404;
      } else {
        req.response.add(List.filled(1024, 7));
      }
      req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  String url(String name) => 'http://127.0.0.1:${server.port}/a/$name?vuutv=x';

  test('downloads the voice clip once and reuses the cached file', () async {
    final first = await fetchCommentVoice(url('v.m4a'), dir: dir);
    expect(first.path.endsWith('.m4a'), isTrue);
    expect(await first.length(), 1024);
    final again = await fetchCommentVoice(url('v.m4a'), dir: dir);
    expect(again.path, first.path);
    expect(hits, 1);
  });

  test('a failed download throws and leaves no partial file', () async {
    await expectLater(fetchCommentVoice(url('missing.m4a'), dir: dir), throwsA(isA<HttpException>()));
    expect(dir.listSync(), isEmpty);
  });
}
