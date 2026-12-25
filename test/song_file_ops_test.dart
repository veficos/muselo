import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/components/common/badge.dart' show SongOrigin, songOriginOf;
import 'package:muselo/core/song_file_ops.dart' show normalizeSongFileBase;

void main() {
  test('normalizeSongFileBase 去掉首尾空白，拒绝空名与非法字符', () {
    expect(normalizeSongFileBase('  歌名 - 歌手 '), '歌名 - 歌手');
    expect(normalizeSongFileBase(''), isNull);
    expect(normalizeSongFileBase('   '), isNull);
    expect(normalizeSongFileBase('a/b'), isNull);
    expect(normalizeSongFileBase(r'a\b'), isNull);
    expect(normalizeSongFileBase('what?'), isNull);
    expect(normalizeSongFileBase('ends.'), isNull);
    expect(normalizeSongFileBase('..'), isNull);
  });

  test('songOriginOf 区分本地、网盘与在线', () {
    expect(songOriginOf('local'), SongOrigin.local);
    expect(songOriginOf('cloud'), SongOrigin.cloud);
    expect(songOriginOf('kw'), SongOrigin.online);
    expect(songOriginOf(null), SongOrigin.online);
  });
}
