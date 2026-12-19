import '../../legacy_undefined.dart' show legacyProperty;
import '../../legacy_string.dart';
import '../base.dart';
import 'singer.dart';
import 'comment.dart';
import 'hot_search.dart';
import 'leaderboard.dart';
import 'lyric.dart' as lyric;
import 'music_search.dart';
import 'pic.dart' as pic;
import 'song_list.dart';
import 'tip_search.dart';

class KwSource extends MusicSource {
  @override
  String get id => 'kw';

  @override
  final SingerApi singer = KwSinger();

  @override
  final TipSearchApi tipSearch = KwTipSearch();
  @override
  final MusicSearchApi musicSearch = KwMusicSearch();
  @override
  final LeaderboardApi leaderboard = KwLeaderboard();
  @override
  final SongListApi songList = KwSongList();
  @override
  final HotSearchApi hotSearch = KwHotSearch();
  @override
  final CommentApi comment = KwComment();

  @override
  CancelableResult<Map<String, dynamic>> getLyric(
    Map<String, dynamic> songInfo, [
    bool isGetLyricx = true,
  ]) => lyric.getLyric(songInfo, isGetLyricx);

  @override
  Future<dynamic> getPic(Map<String, dynamic> songInfo) => pic.getPic(songInfo);

  @override
  String getMusicDetailPageUrl(Map<String, dynamic> songInfo) =>
      'http://www.kuwo.cn/play_detail/${legacyString(legacyProperty(songInfo, 'songmid'))}';
}

final kw = KwSource();
