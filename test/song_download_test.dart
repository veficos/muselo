import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/cloud/downloads.dart';
import 'package:muselo/core/cloud/library.dart';
import 'package:muselo/core/online_download.dart';
import 'package:muselo/store/setting/state.dart';

// 歌曲下载测试：哪些歌可下载及其去重键、下载文件命名规则等。

void main() {
  test('which songs can be downloaded', () {
    final online = {'id': 'kw_1', 'name': 'A', 'singer': 'B', 'source': 'kw', 'meta': {}};
    expect(onlineDownloadKeyOf(online), 'online\nkw\nkw_1');
    expect(songDownloadKeyOf(online), 'online\nkw\nkw_1');
    expect(isOnlineSong({'id': 'x', 'source': 'local', 'meta': {}}), isFalse);
    expect(songDownloadKeyOf({'id': 'x', 'source': 'local', 'meta': {}}), isNull);
    final cloud = {
      'id': 'cloud_a_1',
      'name': 'A',
      'source': 'cloud',
      'meta': {
        'cloud': {'account': 'acc', 'file': 'f1', 'name': 'A.mp3'},
      },
    };
    expect(onlineDownloadKeyOf(cloud), isNull);
    expect(songDownloadKeyOf(cloud), 'acc\nf1');
  });

  test('file name follows the download file name setting', () {
    final song = {'id': 'kw_1', 'name': 'Song: 1', 'singer': 'Singer', 'source': 'kw', 'meta': {}};
    final saved = settingState.setting['download.fileName'];
    addTearDown(() => settingState.setting['download.fileName'] = saved);
    settingState.setting['download.fileName'] = '歌名 - 歌手';
    expect(onlineSongBaseName(song), 'Song_ 1 - Singer');
    settingState.setting['download.fileName'] = '歌手 - 歌名';
    expect(onlineSongBaseName(song), 'Singer - Song_ 1');
    expect(onlineSongBaseName({...song, 'singer': ''}), 'Song_ 1');
  });

  test('audio format from url and content', () {
    expect(urlAudioExt('http://x/a/b.FLAC?vkey=1'), 'flac');
    expect(urlAudioExt('http://x/a.b/stream?x=1.mp3'), isNull);
    expect(urlAudioExt('http://x/a/b.php'), isNull);
    expect(sniffAudioExt('fLaC\x00'.codeUnits), 'flac');
    expect(sniffAudioExt('ID3\x04'.codeUnits), 'mp3');
    expect(sniffAudioExt([0xFF, 0xFB, 0x90, 0x00]), 'mp3');
    expect(sniffAudioExt([0xFF, 0xF1, 0x50, 0x80]), 'aac');
    expect(sniffAudioExt('\x00\x00\x00\x20ftypM4A '.codeUnits), 'm4a');
    expect(sniffAudioExt('RIFF\x00\x00\x00\x00WAVE'.codeUnits), 'wav');
    expect(sniffAudioExt('<html>'.codeUnits), isNull);
  });

  group('fetchSongToFile', () {
    late HttpServer server;
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('muselo_dl');
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        if (r.uri.path == '/missing') {
          r.response.statusCode = 404;
          await r.response.close();
          return;
        }
        if (r.uri.path == '/slow') {
          r.response.contentLength = 4 << 20;
          r.response.add(List.filled(256 << 10, 1));
          await r.response.flush();
          await Future<void>.delayed(const Duration(seconds: 5));
          await r.response.close().catchError((Object _) {});
          return;
        }
        r.response.headers.set('x-ua', r.headers.value('user-agent') ?? '');
        r.response.contentLength = 4;
        r.response.add('fLaC'.codeUnits);
        await r.response.close();
      });
    });
    tearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });

    test('writes the file and reports progress', () async {
      final target = File('${dir.path}/a.mp3');
      final progress = <(int, int)>[];
      final n = await fetchSongToFile('http://127.0.0.1:${server.port}/ok', const {'User-Agent': 'UA'}, target,
          onProgress: (r, t) => progress.add((r, t)));
      expect(n, 4);
      expect(await target.readAsString(), 'fLaC');
      expect(progress.last, (4, 4));
      expect(File('${target.path}.part').existsSync(), isFalse);
    });

    test('http errors leave no partial file', () async {
      final target = File('${dir.path}/b.mp3');
      await expectLater(fetchSongToFile('http://127.0.0.1:${server.port}/missing', const {}, target), throwsA(anything));
      expect(target.existsSync(), isFalse);
      expect(File('${target.path}.part').existsSync(), isFalse);
    });

    test('cancel aborts and removes the partial file', () async {
      final target = File('${dir.path}/c.mp3');
      final cancel = CloudDownloadCancel();
      final f = fetchSongToFile('http://127.0.0.1:${server.port}/slow', const {}, target, cancel: cancel, onProgress: (r, t) {
        if (r > 0) cancel.cancel();
      });
      await expectLater(f, throwsA(isA<CloudDownloadCanceled>()));
      expect(target.existsSync(), isFalse);
      expect(File('${target.path}.part').existsSync(), isFalse);
    });
  });
}
