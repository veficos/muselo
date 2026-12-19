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

class KgSource extends MusicSource {
  @override
  String get id => 'kg';

  @override
  final SingerApi singer = KgSinger();

  @override
  final TipSearchApi tipSearch = KgTipSearch();
  @override
  final MusicSearchApi musicSearch = KgMusicSearch();
  @override
  final LeaderboardApi leaderboard = KgLeaderboard();
  @override
  final SongListApi songList = KgSongList();
  @override
  final HotSearchApi hotSearch = KgHotSearch();
  @override
  final CommentApi comment = KgComment();

  @override
  CancelableResult<Map<String, dynamic>> getLyric(
    Map<String, dynamic> songInfo,
  ) => lyric.getLyric(songInfo);

  @override
  Future<String> getPic(Map<String, dynamic> songInfo) => pic.getPic(songInfo);

  @override
  String getMusicDetailPageUrl(Map<String, dynamic> songInfo) =>
      'https://www.kugou.com/song/#hash=${legacyString(legacyProperty(songInfo, 'hash'))}&album_id=${legacyString(legacyProperty(songInfo, 'albumId'))}';
}

final kg = KgSource();
