import '../../../config/global_data.dart';
import '../../legacy_undefined.dart' show legacyNullish, legacyProperty;
import '../base.dart';
import 'song_list.dart';
import 'utils.dart';

/// 听友FM（参考 tingshu）：有声书。只有书单（榜单、分类、搜索书）与播放，没有单曲搜索、歌词与评论。
/// 播放地址优先交给当前音乐源脚本（muselo-source 的听友FM 音源）；当前脚本不支持时由应用自己取。
class TySource extends MusicSource {
  @override
  String get id => 'ty';

  @override
  final SongListApi songList = TySongList();

  bool get _scriptSupports => !legacyNullish(legacyProperty(muselo.qualityList, 'ty'));

  @override
  CancelableResult<Map<String, dynamic>> getMusicUrl(Map<String, dynamic> songInfo, String type) {
    final songmid = songInfo['songmid']?.toString() ?? '';
    Future<Map<String, dynamic>> builtin() =>
        tyResolveMusicUrl(songmid).then((url) => <String, dynamic>{'type': '128k', 'url': url});
    if (_scriptSupports) {
      try {
        final r = super.getMusicUrl(songInfo, type);
        return CancelableResult(r.promise.catchError((Object _) => builtin()), r.cancelHttp);
      } catch (_) {}
    }
    return CancelableResult(builtin());
  }

  @override
  CancelableResult<Map<String, dynamic>> getLyric(Map<String, dynamic> songInfo) =>
      CancelableResult(Future.value(<String, dynamic>{'lyric': '', 'tlyric': '', 'rlyric': '', 'muselolyric': ''}));

  @override
  Future<dynamic> getPic(Map<String, dynamic> songInfo) async {
    final img = songInfo['img']?.toString() ?? '';
    if (img.isNotEmpty) return img;
    final (albumId, _) = tyParseSongmid(songInfo['songmid']?.toString() ?? '');
    return (await tyRequest('album/$albumId'))['cover_url'];
  }

  @override
  String getMusicDetailPageUrl(Map<String, dynamic> songInfo) {
    final (albumId, _) = tyParseSongmid(songInfo['songmid']?.toString() ?? '');
    return 'https://tingyoufm.com/listening/album/$albumId';
  }
}

final ty = TySource();
