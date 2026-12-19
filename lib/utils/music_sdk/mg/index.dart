import '../../legacy_undefined.dart' show legacyProperty;
import '../../legacy_string.dart';
import '../base.dart';
import 'singer.dart';
import 'comment.dart' as mg_comment;
import 'hot_search.dart' as mg_hot_search;
import 'leaderboard.dart' as mg_leaderboard;
import 'lyric.dart' as mg_lyric;
import 'music_search.dart' as mg_music_search;
import 'pic.dart' as mg_pic;
import 'song_list.dart' as mg_song_list;

class MgSource extends MusicSource {
  @override
  String get id => 'mg';

  @override
  final SingerApi singer = MgSinger();

  @override
  mg_song_list.MgSongList get songList => mg_song_list.songList;
  @override
  mg_music_search.MgMusicSearch get musicSearch => mg_music_search.musicSearch;
  @override
  mg_leaderboard.MgLeaderboard get leaderboard => mg_leaderboard.leaderboard;
  @override
  mg_hot_search.MgHotSearch get hotSearch => mg_hot_search.hotSearch;
  @override
  mg_comment.MgComment get comment => mg_comment.comment;

  @override
  CancelableResult<Map<String, dynamic>> getLyric(
    Map<String, dynamic> songInfo,
  ) {
    return mg_lyric.lyric.getLyric(songInfo);
  }

  @override
  Future<String> getPic(Map<String, dynamic> songInfo) {
    return mg_pic.pic.getPic(songInfo);
  }

  @override
  String getMusicDetailPageUrl(Map<String, dynamic> songInfo) {
    return 'http://music.migu.cn/v3/music/song/${legacyString(legacyProperty(songInfo, 'copyrightId'))}';
  }
}

final mg = MgSource();
