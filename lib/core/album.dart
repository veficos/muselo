import '../config/constant.dart' show ComponentIds;
import '../lang/i18n.dart';
import '../navigation/navigation.dart' as navigations;
import '../store/common/state.dart' show commonState;
import '../utils/music_sdk/index.dart' show musicSdk;

// 专辑页：点歌曲的专辑名后列出这张专辑的全部歌曲。
//
// 与歌手页（core/singer.dart）一样复用歌单详情页：歌单 id 写作 `album__<albumId>`，歌单详情取歌曲时
// （core/songlist.dart）遇到这个前缀就改走 [getAlbumListDetail]。albumId 是平台脚本自己放进歌曲里的专辑 id，
// 所以只能在歌曲所属的平台上打开；本地、网盘歌曲没有专辑 id。

/// 专辑页使用的虚拟歌单 id 前缀。
const albumListIdPrefix = 'album__';

/// [id] 是否为专辑页的虚拟歌单 id。
bool isAlbumListId(String id) => id.startsWith(albumListIdPrefix);

String _idOf(String listId) => listId.substring(albumListIdPrefix.length);

/// 读取歌曲的专辑 id 与专辑名（已去首尾空白）：新格式在 meta 中，旧格式（平台返回的原始歌曲）在顶层。
({String id, String name}) albumOf(Map musicInfo) {
  final meta = musicInfo['meta'];
  final src = meta is Map ? meta : musicInfo;
  String read(String key) {
    final v = src[key];
    return v == null ? '' : v.toString().trim();
  }

  return (id: read('albumId'), name: read('albumName'));
}

/// 能否从这首歌打开专辑页：专辑名与专辑 id 都有效（id 不为 '0'），且歌曲所属平台提供专辑接口。
bool canOpenAlbum(Map musicInfo) {
  final album = albumOf(musicInfo);
  if (album.id.isEmpty || album.id == '0' || album.name.isEmpty) return false;
  return musicSdk[musicInfo['source']?.toString() ?? '']?.album != null;
}

/// 以歌单详情的格式返回专辑歌曲的第 [page] 页：`{list: [旧格式歌曲], page, limit, total, source, info}`。
///
/// 平台不支持专辑时抛出异常；info.desc 由歌手、歌曲数与专辑简介拼成。
Future<Map<String, dynamic>> getAlbumListDetail(String source, String listId, int page) async {
  final api = musicSdk[source]?.album;
  if (api == null) throw Exception('album not supported: $source');
  final result = await api.getSongs(_idOf(listId), page);
  final total = result['total'] is num ? result['total'] as num : (result['list'] as List?)?.length ?? 0;
  final info = result['info'] is Map ? result['info'] as Map : const {};
  final singer = info['singer']?.toString() ?? '';
  final desc = info['desc']?.toString().trim() ?? '';
  return {
    'list': result['list'] ?? const [],
    'page': page,
    'limit': api.limit,
    'total': total,
    'source': source,
    'info': {
      'name': info['name']?.toString() ?? '',
      'img': info['img'],
      'desc': [
        if (singer.isNotEmpty) singer,
        i18n.t('singer_song_count', {'count': '$total'}),
        if (desc.isNotEmpty) desc,
      ].join(' · '),
      'author': singer,
      'play_count': '',
    },
  };
}

/// 打开歌曲 [musicInfo] 所在的专辑页；不满足 [canOpenAlbum] 时什么也不做。
/// [closePlayDetail] 为 true 时（从「正在播放」页点进来）先收起播放详情页再打开。
Future<void> openAlbumOf(Map musicInfo, {bool closePlayDetail = false}) async {
  if (!canOpenAlbum(musicInfo)) return;
  final album = albumOf(musicInfo);
  final playDetailId = closePlayDetail ? commonState.componentIds[ComponentIds.playDetail] : null;
  if (playDetailId != null) {
    try {
      await navigations.pop(playDetailId);
    } catch (_) {}
  }
  navigations.pushSonglistDetailScreenFor({
    'id': '$albumListIdPrefix${album.id}',
    'name': album.name,
    'source': musicInfo['source']?.toString() ?? '',
    'img': null,
    'desc': '',
    'author': '',
    'play_count': '',
  });
}

/// 取播放信息（playerState.playMusicInfo）中的歌曲本身；下载列表的项（带 progress 字段）取其 metadata.musicInfo。
Map? songOfPlayInfo(Map playMusicInfo) {
  final m = playMusicInfo['musicInfo'];
  if (m is! Map) return null;
  if (m.containsKey('progress')) {
    final meta = m['metadata'];
    return meta is Map && meta['musicInfo'] is Map ? meta['musicInfo'] as Map : null;
  }
  return m;
}
