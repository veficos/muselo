import '../../../config/global_data.dart';
import '../../../store/setting/state.dart';
import '../../legacy_undefined.dart' show legacyNullish, legacyProperty;
import '../base.dart';
import 'comment.dart';
import 'leaderboard.dart';
import 'music_search.dart';
import 'music_url.dart';
import 'singer.dart';
import 'song_list.dart';
import 'utils.dart';

/// 哔哩哔哩（参考 listen1 的 bilibili.js）：视频搜索、音乐区排行、收藏夹 / 多 P 视频歌单、UP 主、评论。
/// 播放地址优先交给当前音乐源脚本（例如 muselo-source 的 Bilibili 音源）；
/// 当前脚本不支持哔哩哔哩时由应用自己解析，切换到其他平台的音源也能播放。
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

  bool get _scriptSupports => !legacyNullish(legacyProperty(muselo.qualityList, 'bi'));

  @override
  CancelableResult<Map<String, dynamic>> getMusicUrl(Map<String, dynamic> songInfo, String type) {
    final songmid = songInfo['songmid']?.toString() ?? '';
    Future<Map<String, dynamic>> builtin(String quality) =>
        biResolveMusicUrl(songmid, quality).then((r) => <String, dynamic>{'type': r.type, 'url': r.url});
    if (_scriptSupports) {
      try {
        final r = super.getMusicUrl(songInfo, type);
        // 脚本取不到地址时退回应用自己解析
        return CancelableResult(r.promise.catchError((Object _) => builtin(type)), r.cancelHttp);
      } catch (_) {}
    }
    // 没有脚本时 type 总是 128k（音质列表里没有 bi），按设置的播放音质选音轨
    return CancelableResult(builtin(settingState.setting['player.playQuality']?.toString() ?? '320k'));
  }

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
