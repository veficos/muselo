import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/local_folder_lists.dart';
import 'package:muselo/core/local_music.dart';

void main() {
  late Directory root;
  setUp(() async => root = await Directory.systemTemp.createTemp('muselo_local'));
  tearDown(() => root.delete(recursive: true));

  Future<void> touch(String rel) async {
    final f = File('${root.path}/$rel');
    await f.parent.create(recursive: true);
    await f.writeAsBytes(const [0]);
  }

  test('scan skips system folders at the root and keeps music folders', () async {
    await touch('a.mp3');
    await touch('Music/Muselo/Online/b.flac');
    await touch('Music/Muselo/Online/b.lrc');
    await touch('Download/c.m4a');
    await touch('Android/data/x/d.mp3');
    await touch('Notifications/ding.ogg');
    await touch('.hidden/e.mp3');
    await touch('Music/.nomedia/f.mp3');
    final folders = await scanLocalFolders(root.path, skipRootDirs: androidSkipRootDirs);
    expect([for (final f in folders) f.relPath], ['', 'Download', 'Music/Muselo/Online']);
    expect(folders.last.files.single, endsWith('/b.flac'));
  });

  test('folder labels', () {
    final r = LocalMusicRoot(root.path, 'Internal Storage');
    final folders = localMusicFoldersOf(r, [
      LocalFolder('', ['${root.path}/a.mp3']),
      LocalFolder('Music/Muselo', ['${root.path}/Music/Muselo/b.mp3']),
    ]);
    expect([for (final f in folders) f.label], ['Internal Storage', 'Internal Storage / Music / Muselo']);
    expect(folders.last.path, '${root.path}/Music/Muselo');
  });

  test('all songs sort by title then singer', () {
    final sorted = sortLocalSongs([
      {'id': '1', 'name': 'beta', 'singer': 'Z'},
      {'id': '2', 'name': 'Alpha', 'singer': 'B'},
      {'id': '3', 'name': 'beta', 'singer': 'A'},
    ]);
    expect([for (final s in sorted) s['id']], ['2', '3', '1']);
  });

  test('songs without tags fall back to the file name', () {
    final info = localFallbackMusicInfo('/x/My Song.flac');
    expect((info['name'], info['source'], (info['meta'] as Map)['filePath']), ('My Song', 'local', '/x/My Song.flac'));
  });
}
