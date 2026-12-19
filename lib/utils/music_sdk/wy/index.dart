import '../../legacy_undefined.dart' show legacyProperty;
import '../../legacy_string.dart';
import '../base.dart';
import 'singer.dart';
import 'comment.dart' as c;
import 'hot_search.dart' as h;
import 'leaderboard.dart' as l;
import 'lyric.dart' as ly;
import 'music_info.dart';
import 'music_search.dart' as ms;
import 'song_list.dart' as sl;

class WySource extends MusicSource {
  @override
  String get id => 'wy';

  @override
  final SingerApi singer = WySinger();

  @override
  l.WyLeaderboard get leaderboard => l.leaderboard;
  @override
  ms.WyMusicSearch get musicSearch => ms.musicSearch;
  @override
  sl.WySongList get songList => sl.songList;
  @override
  h.WyHotSearch get hotSearch => h.hotSearch;
  @override
  c.WyComment get comment => c.comment;

  @override
  CancelableResult<Map<String, dynamic>> getLyric(
    Map<String, dynamic> songInfo,
  ) {
    return ly.getLyric(songInfo['songmid']);
  }

  @override
  Future<dynamic> getPic(Map<String, dynamic> songInfo) {
    final requestObj = getMusicInfo(songInfo['songmid']);
    return requestObj.promise.then(
      (info) => legacyProperty(legacyProperty(info, 'al'), 'picUrl'),
    );
  }

  @override
  String getMusicDetailPageUrl(Map<String, dynamic> songInfo) {
    return 'https://music.163.com/#/song?id=${legacyString(legacyProperty(songInfo, 'songmid'))}';
  }
}

final wy = WySource();
