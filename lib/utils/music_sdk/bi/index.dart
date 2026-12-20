import '../base.dart';
import 'comment.dart';
import 'leaderboard.dart';
import 'music_search.dart';
import 'singer.dart';
import 'song_list.dart';
import 'utils.dart';

/// 哔哩哔哩（参考 listen1 的 bilibili.js）：视频搜索、音乐区排行、收藏夹 / 多 P 视频歌单、UP 主、评论。
/// 播放地址由当前音频源脚本（例如 muselo-source 的 Bilibili 音源）提供，应用不内置解析。
class BiSource extends MusicSource {
  @override
  String get id => 'bi';

  @override
  final MusicSearchApi musicSearch = BiMusicSearch();
  @override
  final LeaderboardApi leaderboard = BiLeaderboard();
  @override
  final SongListApi songList = BiSongList();
  @override
  final CommentApi comment = BiComment();
  @override
  final SingerApi singer = BiSinger();

  /// 哔哩哔哩没有公开的歌词（CC 字幕需要登录）。
  @override
  CancelableResult<Map<String, dynamic>> getLyric(Map<String, dynamic> songInfo) =>
      CancelableResult(Future.value(<String, dynamic>{'lyric': '', 'tlyric': '', 'rlyric': '', 'muselolyric': ''}));

  @override
  Future<dynamic> getPic(Map<String, dynamic> songInfo) async {
    final img = songInfo['img']?.toString() ?? '';
    if (img.isNotEmpty) return img;
    final songmid = songInfo['songmid']?.toString() ?? '';
    if (!songmid.startsWith('BV')) return null;
    return biImage((await biView(biParseSongmid(songmid).$1))['pic']);
  }

  @override
  String getMusicDetailPageUrl(Map<String, dynamic> songInfo) {
    final songmid = songInfo['songmid']?.toString() ?? '';
    if (songmid.startsWith('au')) return 'https://www.bilibili.com/audio/$songmid';
    return 'https://www.bilibili.com/video/${biParseSongmid(songmid).$1}';
  }
}

final bi = BiSource();
