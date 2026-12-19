import '../../legacy_undefined.dart' show legacyProperty;
import '../../legacy_string.dart';
import '../base.dart';
import 'singer.dart';
import 'comment.dart' as c;
import 'hot_search.dart' as h;
import 'leaderboard.dart' as l;
import 'lyric.dart' as ly;
import 'music_search.dart' as ms;
import 'song_list.dart' as sl;

class TxSource extends MusicSource {
  @override
  String get id => 'tx';

  @override
  final SingerApi singer = TxSinger();

  @override
  l.TxLeaderboard get leaderboard => l.leaderboard;
  @override
  sl.TxSongList get songList => sl.songList;
  @override
  ms.TxMusicSearch get musicSearch => ms.musicSearch;
  @override
  h.TxHotSearch get hotSearch => h.hotSearch;
  @override
  c.TxComment get comment => c.comment;

  @override
  CancelableResult<Map<String, dynamic>> getLyric(
    Map<String, dynamic> songInfo,
  ) {
    return ly.lyric.getLyric(songInfo);
  }

  @override
  Future<String> getPic(Map<String, dynamic> songInfo) async {
    return 'https://y.gtimg.cn/music/photo_new/T002R500x500M000${legacyString(legacyProperty(songInfo, 'albumId'))}.jpg';
  }

  @override
  String getMusicDetailPageUrl(Map<String, dynamic> songInfo) {
    return 'https://y.qq.com/n/yqq/song/${legacyString(legacyProperty(songInfo, 'songmid'))}.html';
  }
}

final tx = TxSource();
