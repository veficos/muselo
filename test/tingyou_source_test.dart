import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/music_sdk/index.dart';
import 'package:muselo/utils/music_sdk/ty/song_list.dart';
import 'package:muselo/utils/music_sdk/ty/utils.dart';

void main() {
  test('a chapter becomes a song keyed by book id and 1-based index', () {
    final song = tySong(
      book: {'id': 3327311646, 'title': '青山', 'author': '会说话的肘子', 'teller': '头陀渊讲故事', 'cover_url': 'https://x/c.jpg'},
      chapter: {'id': 310839824, 'index': 1, 'title': '第1集 归零', 'duration': 399},
    );
    expect(song['songmid'], '3327311646_1');
    expect(song['singer'], '头陀渊讲故事');
    expect(song['albumName'], '青山');
    expect(song['interval'], '06:39');
    expect(song['source'], 'ty');
    expect(tyParseSongmid(song['songmid'] as String), ('3327311646', '1'));
  });

  test('singer falls back to the author when there is no teller', () {
    expect(tySinger({'author': '单田芳', 'teller': ''}), '单田芳');
  });

  test('bad song ids are rejected', () {
    expect(() => tyParseSongmid('nounderscore'), throwsA(isA<TyApiException>()));
  });

  group('book list filters', () {
    Map<String, dynamic> filters() => {
          'sorts': [
            {'key': 'comprehensive', 'name': '综合排序'},
            {'key': 'popular', 'name': '播放最多'},
          ],
          'statuses': [
            {'key': 0, 'name': '已完结'},
            {'key': 1, 'name': '连载中'},
          ],
          'categories': [
            {
              'id': 2,
              'name': '有声小说',
              'types': [
                {'id': 46, 'name': '玄幻奇幻'},
                {'id': 11, 'name': '武侠小说'},
              ],
            },
            {
              'id': 1,
              'name': '评书',
              'types': [
                {'id': 1, 'name': '单田芳'},
              ],
            },
          ],
        };

    test('sorts are the two categories; tags group types per category, sort and status', () async {
      final api = TySongList(request: (path, query) async => path == 'filters' ? filters() : {});
      expect(api.sortList.map((e) => e['id']), ['2', '1']);
      expect(api.multiSelectTagGroups, {'t'});
      final tags = (await api.getTags())['tags'] as List;
      expect(tags.map((g) => g['name']), ['分类', '分类', '排序', '状态']);
      expect(tags.map((g) => g['sortId']), ['2', '1', null, null]);
      expect((tags[0]['list'] as List).map((t) => t['id']), ['t:46', 't:11']);
      expect((tags[2]['list'] as List).map((t) => t['id']), ['s:comprehensive', 's:popular']);
      expect((tags[3]['list'] as List).map((t) => t['id']), ['st:0', 'st:1']);
    });

    test('falls back to built-in filters when the filters request fails', () async {
      final api = TySongList(request: (path, query) async => throw Exception('offline'));
      final tags = (await api.getTags())['tags'] as List;
      expect(tags.length, 4);
      expect((tags[0]['list'] as List).length, TySongList.fallbackCategories.first.types.length);
    });

    test('several types are sent as repeated params with sort and status', () async {
      Map<String, dynamic>? sent;
      final api = TySongList(request: (path, query) async {
        if (path == 'filters') return filters();
        sent = query;
        return {
          'data': [
            {'id': 7, 'title': '书', 'teller': '主播'},
          ],
          'page': 1,
          'pages': 3,
        };
      });
      final r = await api.getList('2', 't:11|t:46|t:1|s:popular|st:1', 1);
      // t:1 belongs to 评书 and is dropped under 有声小说
      expect(sent, {'category': '2', 'type': ['11', '46'], 'sort': 'popular', 'status': '1', 'page': 1});
      expect(tyQueryString(sent!), 'category=2&type=11&type=46&sort=popular&status=1&page=1');
      expect((r['list'] as List).single['name'], '书');
      expect(r['total'], greaterThan(1));

      await api.getList('recommend', '', 2);
      expect(sent, {'category': '2', 'type': <String>[], 'sort': 'comprehensive', 'status': null, 'page': 2});
      expect(tyQueryString(sent!), 'category=2&sort=comprehensive&page=2');
    });

    test('switching category drops the other category\'s types', () async {
      final api = TySongList(request: (path, query) async => filters());
      await api.getTags();
      expect(api.normalizeTagId('1', 't:11|t:1|s:popular'), 't:1|s:popular');
      expect(api.normalizeTagId('2', 't:11|t:1|st:0'), 't:11|st:0');
    });
  });

  test('registered as a song-list-only source with a detail page url', () {
    final ty = musicSdk['ty']!;
    expect(ty.songList, isNotNull);
    expect(ty.musicSearch, isNull);
    expect(ty.getMusicDetailPageUrl({'songmid': '42_3'}), 'https://tingyoufm.com/listening/album/42');
    expect(sourceMediaHeaders('ty'), isNull);
  });
}
