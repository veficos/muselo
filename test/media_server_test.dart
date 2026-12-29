import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/cloud/library.dart';
import 'package:muselo/core/cloud/models.dart';
import 'package:muselo/core/cloud/providers.dart';
import 'package:muselo/core/cloud/providers/emby.dart';
import 'package:muselo/core/cloud/providers/plex.dart';

void main() {
  test('media server providers', () {
    expect([for (final p in mediaServerProviders) p.id], ['plex', 'emby', 'jellyfin']);
    expect(mediaServerProviders.every((p) => p.media && p.network), isTrue);
    expect(cloudProviderById('jellyfin'), same(jellyfinProvider));
    expect(cloudProviders.any((p) => p.media), isFalse);
  });

  test('server address', () {
    expect(parseMediaServerBase('192.168.1.10:8096').toString(), 'http://192.168.1.10:8096');
    expect(parseMediaServerBase('https://media.example.com/emby/').toString(), 'https://media.example.com/emby');
    expect(() => parseMediaServerBase('ftp://x'), throwsA(isA<CloudException>()));
    expect(() => parseMediaServerBase('http://u:p@x'), throwsA(isA<CloudException>()));
  });

  test('auth headers keep the token out of urls', () {
    final j = mediaServerHeaders(jellyfin: true, deviceId: 'd1', token: 't1');
    expect(j['Authorization'], contains('Token="t1"'));
    expect(j.containsKey('X-Emby-Token'), isFalse);
    final e = mediaServerHeaders(jellyfin: false, deviceId: 'd1', token: 't1');
    expect(e['X-Emby-Token'], 't1');
    expect(e['X-Emby-Authorization'], allOf(contains('DeviceId="d1"'), isNot(contains('t1'))));
  });

  test('emby/jellyfin track', () {
    final f = embyTrackFile({
      'Id': 'a1',
      'Name': 'Song: One',
      'Artists': ['A', 'B'],
      'Album': 'Al',
      'AlbumId': 'al1',
      'AlbumPrimaryImageTag': 'tag9',
      'RunTimeTicks': 2155000000,
      'Container': 'flac',
      'HasLyrics': true,
      'MediaSources': [
        {'Size': 1234},
      ],
    }, jellyfin: true);
    expect(f.isDir, isFalse);
    expect(f.name, 'Song_ One.flac');
    expect(f.size, 1234);
    final t = f.track!;
    expect((t.title, t.artist, t.album, t.duration), ('Song: One', 'A、B', 'Al', 215));
    expect(t.coverId, 'cover:al1:tag9');
    expect(t.lyricsId, 'lyrics:a1');
    // Emby 没有歌词接口，lyricsId 恒为 null；没有封面时 coverId 也为 null。
    final e = embyTrackFile({'Id': 'b', 'Name': 'x', 'AlbumArtist': 'Z', 'HasLyrics': true}, jellyfin: false);
    expect((e.track!.artist, e.track!.coverId, e.track!.lyricsId, e.ext), ('Z', null, null, 'mp3'));
  });

  test('jellyfin lyrics to lrc', () {
    final lrc = jellyfinLyricsToLrc({
      'Lyrics': [
        {'Text': 'hello', 'Start': 0},
        {'Text': 'world', 'Start': 615300000},
        {'Text': 'plain'},
      ],
    });
    expect(lrc, '[00:00.00]hello\n[01:01.53]world\nplain\n');
    expect(jellyfinLyricsToLrc(null), '');
  });

  test('plex track and connections', () {
    final f = plexTrackFile({
      'ratingKey': '42',
      'title': 'T',
      'grandparentTitle': 'Artist',
      'originalTitle': 'Feat',
      'parentTitle': 'Album',
      'duration': 183500,
      'parentThumb': '/library/metadata/40/thumb/1',
      'Media': [
        {
          'container': 'mp3',
          'Part': [
            {'key': '/library/parts/7/1/file.flac', 'size': 99, 'container': 'flac'},
          ],
        },
      ],
    });
    expect(f.id, '/library/parts/7/1/file.flac');
    expect(f.name, 'T.flac');
    expect((f.track!.artist, f.track!.album, f.track!.duration), ('Feat', 'Album', 183));
    expect(f.track!.coverId, 'cover:/library/metadata/40/thumb/1');
    expect(
      plexConnectionOrder([
        {'uri': 'https://relay', 'relay': true},
        {'uri': 'https://remote/', 'local': false},
        {'uri': 'http://lan', 'local': true},
      ]),
      ['http://lan', 'https://remote', 'https://relay'],
    );
  });

  test('song info uses server metadata', () {
    final account = CloudAccount(id: 'acc', provider: 'jellyfin', name: 'J');
    final files = [
      const CloudFile(id: 'z', name: 'Z.mp3', isDir: false, track: CloudTrack(title: 'Zed', artist: 'S', album: 'A', duration: 61, coverId: 'cover:z:t')),
      const CloudFile(id: 'a', name: 'A.mp3', isDir: false, track: CloudTrack(title: 'Ay')),
    ];
    final songs = cloudFolderSongs(account, files);
    // 歌曲保持服务器返回的顺序，不按名称重排。
    expect([for (final s in songs) s['name']], ['Zed', 'Ay']);
    final m = songs.first;
    expect((m['singer'], m['interval'], (m['meta'] as Map)['albumName']), ('S', '01:01', 'A'));
    final pic = (m['meta'] as Map)['picUrl'] as String;
    expect(pic, startsWith('http://127.0.0.1:'));
    expect(pic, contains('/c/acc/'));
    expect(songs.last['interval'], isNull);
    expect(isCloudAudioFile(const CloudFile(id: 'x', name: 'noext', isDir: false, track: CloudTrack(title: 'x'))), isTrue);
  });
}
