import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/cloud/models.dart';
import 'package:muselo/core/cloud/providers/emby.dart';
import 'package:muselo/core/cloud/providers/plex.dart';
import 'package:muselo/core/cloud/drive.dart';

// 用本机假服务器模拟 Jellyfin / Emby / Plex 接口，检查驱动发出的请求（路径、参数、请求头）以及对响应的解析。
void main() {
  late HttpServer server;
  late String base;
  final seen = <HttpRequest>[];
  final seenHeaders = <Map<String, String>>[];

  Future<void> reply(HttpRequest r, Object body, {int status = 200}) async {
    r.response.statusCode = status;
    r.response.headers.contentType = ContentType.json;
    r.response.write(jsonEncode(body));
    await r.response.close();
  }

  setUp(() async {
    seen.clear();
    seenHeaders.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((r) async {
      seen.add(r);
      final h = <String, String>{};
      r.headers.forEach((k, v) => h[k.toLowerCase()] = v.join(','));
      seenHeaders.add(h);
      final p = r.uri.path;
      final q = r.uri.queryParameters;
      // ---------------- Jellyfin / Emby（假 Emby 部署在 /emby 路径下）
      if (p.endsWith('/Users/AuthenticateByName')) {
        if (p == '/Users/AuthenticateByName' && (h['x-emby-authorization'] ?? '').isNotEmpty && h['authorization'] == null) {
          return reply(r, {}, status: 404);
        }
        final body = jsonDecode(await utf8.decodeStream(r)) as Map;
        if (body['Pw'] != 'pw') return reply(r, {}, status: 401);
        return reply(r, {
          'AccessToken': 'tok',
          'ServerId': 'srv',
          'User': {'Id': 'u1', 'ServerName': 'Home'},
        });
      }
      final tokenOk = (h['authorization'] ?? '').contains('Token="tok"') || h['x-emby-token'] == 'tok';
      if (p.contains('/Users/u1/') || p.contains('/Audio/') || p.contains('/Playlists/')) {
        if (!tokenOk) return reply(r, {}, status: 401);
      }
      if (p.endsWith('/Users/u1/Views')) {
        return reply(r, {
          'Items': [
            {'Id': 'v1', 'Name': 'Music', 'CollectionType': 'music'},
            {'Id': 'v2', 'Name': 'Movies', 'CollectionType': 'movies'},
          ],
        });
      }
      if (p.endsWith('/Users/u1/Items') && q['IncludeItemTypes'] == 'Audio' && q['ParentId'] == 'al1') {
        final start = int.parse(q['StartIndex'] ?? '0');
        return reply(r, {
          'TotalRecordCount': 2,
          'Items': [
            if (start == 0)
              {'Id': 't1', 'Name': 'One', 'Artists': ['A'], 'Album': 'Al', 'RunTimeTicks': 1200000000, 'Container': 'flac', 'HasLyrics': true},
            if (start == 0) {'Id': 't2', 'Name': 'Two', 'AlbumArtist': 'A', 'Container': 'mp3'},
          ],
        });
      }
      if (p.endsWith('/Audio/t1/Lyrics')) {
        return reply(r, {
          'Lyrics': [
            {'Text': 'la', 'Start': 10000000},
          ],
        });
      }
      // ---------------- Plex
      if (p == '/identity') return reply(r, {'MediaContainer': {'machineIdentifier': 'm'}});
      if (h['x-plex-token'] != 'ptok' && p.startsWith('/library')) return reply(r, {}, status: 401);
      if (p == '/library/sections') {
        return reply(r, {
          'MediaContainer': {
            'Directory': [
              {'key': '3', 'type': 'artist', 'title': 'Music'},
              {'key': '1', 'type': 'movie', 'title': 'Movies'},
            ],
          },
        });
      }
      if (p == '/library/metadata/9/children') {
        return reply(r, {
          'MediaContainer': {
            'totalSize': 1,
            'Metadata': [
              {
                'type': 'track',
                'ratingKey': '10',
                'title': 'Song',
                'grandparentTitle': 'Art',
                'parentTitle': 'Alb',
                'duration': 61000,
                'thumb': '/library/metadata/9/thumb/5',
                'Media': [
                  {
                    'Part': [
                      {'key': '/library/parts/77/1/file.m4a', 'size': 5, 'container': 'mp4'},
                    ],
                  },
                ],
              },
            ],
          },
        });
      }
      return reply(r, {}, status: 404);
    });
  });

  tearDown(() => server.close(force: true));

  test('jellyfin: login, browse, stream link and lyrics', () async {
    final login = (jellyfinProvider.login as ServerLogin).login;
    await expectLater(login({'url': base, 'username': 'me', 'password': 'bad'}), throwsA(isA<CloudAuthExpired>()));
    final result = await login({'url': '$base/', 'username': 'me', 'password': 'pw'});
    expect(result.name, 'Home · me');
    expect(result.userId, 'u1@srv');
    // Jellyfin 通过 Authorization: MediaBrowser ... 头登录，令牌不出现在 URL 里。
    final authReq = seenHeaders.last;
    expect(authReq['authorization'], allOf(startsWith('MediaBrowser '), contains('Client="Muselo"')));

    final drive = EmbyDrive(CloudAccount(id: 'acc', provider: 'jellyfin', name: 'J', auth: result.auth), jellyfin: true);
    final root = await drive.list('');
    expect([for (final f in root) f.id], ['view:v1', 'playlists']);
    final tracks = await drive.list('album:al1');
    expect([for (final f in tracks) f.track!.title], ['One', 'Two']);
    expect(tracks.first.track!.lyricsId, 'lyrics:t1');
    expect(seen.last.uri.queryParameters['SortBy'], 'ParentIndexNumber,IndexNumber,SortName');

    final link = await drive.link('t1');
    expect(link.url, '$base/Audio/t1/stream?static=true');
    expect(link.url, isNot(contains('tok')));
    expect(link.headers['Authorization'], contains('Token="tok"'));
    final cover = await drive.link('cover:al1:tg');
    expect(Uri.parse(cover.url).path, '/Items/al1/Images/Primary');
    expect(Uri.parse(cover.url).queryParameters['tag'], 'tg');

    final lrc = utf8.decode(await drive.readSmall('lyrics:t1'));
    expect(lrc, '[00:01.00]la\n');
  });

  test('emby: falls back to /emby and uses X-Emby-Token', () async {
    final login = (embyProvider.login as ServerLogin).login;
    final result = await login({'url': base, 'username': 'me', 'password': 'pw'});
    expect(result.auth['url'], '$base/emby');
    final drive = EmbyDrive(CloudAccount(id: 'acc', provider: 'emby', name: 'E', auth: result.auth), jellyfin: false);
    final root = await drive.list('');
    expect(root.first.id, 'view:v1');
    expect(seen.last.uri.path, '/emby/Users/u1/Views');
    expect(seenHeaders.last['x-emby-token'], 'tok');
    final tracks = await drive.list('album:al1');
    // Emby 没有歌词接口，lyricsId 应为空。
    expect(tracks.first.track!.lyricsId, isNull);
  });

  test('jellyfin: expired token is renewed by logging in again with the saved password', () async {
    final login = (jellyfinProvider.login as ServerLogin).login;
    final result = await login({'url': base, 'username': 'me', 'password': 'pw'});
    final account = CloudAccount(id: 'acc2', provider: 'jellyfin', name: 'J', auth: {...result.auth, 'token': 'old'});
    final drive = EmbyDrive(account, jellyfin: true);
    // 旧令牌列目录得到 401。正常流程由 CloudDrive.run 捕获后调 refreshRaw 再重试，但那一步会写本机存储，
    // 所以这里直接调用 refreshRaw。
    await expectLater(drive.listRaw(''), throwsA(isA<CloudAuthExpired>()));
    await drive.refreshRaw();
    expect(account.auth['token'], 'tok');
    expect(account.auth['deviceId'], result.auth['deviceId']);
    expect((await drive.listRaw('')).first.id, 'view:v1');
  });

  test('plex: browse music sections and tracks, links carry the token in headers', () async {
    final account = CloudAccount(
      id: 'p',
      provider: 'plex',
      name: 'P',
      auth: {'url': base, 'token': 'ptok', 'clientId': 'c', 'machineId': 'm', 'connections': [base]},
    );
    final drive = PlexDrive(account);
    final root = await drive.list('');
    expect([for (final f in root) f.id], ['section:3', 'playlists']);
    expect(seenHeaders.last['x-plex-client-identifier'], 'c');
    final tracks = await drive.list('album:9');
    expect(tracks.single.name, 'Song.mp4');
    expect((tracks.single.track!.artist, tracks.single.track!.duration), ('Art', 61));
    final link = await drive.link(tracks.single.id);
    expect(link.url, '$base/library/parts/77/1/file.m4a');
    expect(link.headers['X-Plex-Token'], 'ptok');
    final cover = await drive.link(tracks.single.track!.coverId!);
    expect(Uri.parse(cover.url).queryParameters['url'], '/library/metadata/9/thumb/5');
    expect(cover.url, isNot(contains('ptok')));
  });
}
