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

  test('tags are pingshu and novel categories, sorts are the rank sections', () async {
    final api = TySongList();
    expect(api.sortList.map((e) => e['id']), ['recommend', 'new', 'hot', 'serial']);
    final tags = (await api.getTags())['tags'] as List;
    expect(tags.map((g) => g['name']), ['评书', '小说']);
    expect(((tags[0] as Map)['list'] as List).first['id'], 'c1');
  });

  test('registered as a song-list-only source with a detail page url', () {
    final ty = musicSdk['ty']!;
    expect(ty.songList, isNotNull);
    expect(ty.musicSearch, isNull);
    expect(ty.getMusicDetailPageUrl({'songmid': '42_3'}), 'https://tingyoufm.com/listening/album/42');
    expect(sourceMediaHeaders('ty'), isNull);
  });
}
