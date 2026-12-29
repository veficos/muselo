import 'package:flutter/widgets.dart';

import '../components/ios/ios_alert.dart';
import '../config/constant.dart' show ComponentIds;
import '../store/common/state.dart' show commonState;
import '../lang/i18n.dart';
import '../navigation/navigation.dart' as navigations;
import '../utils/music_sdk/index.dart' show musicSdk, sources, SingerApi;

// 歌手页：点歌手名后列出该歌手在对应平台上的全部歌曲（参考 listen1 的 artist 页）。
//
// 歌手页复用歌单详情页：歌单 id 是 `singer__<歌手名>`，歌单详情取歌曲时（core/songlist.dart）遇到这个前缀
// 就改走 getSingerListDetail。歌曲里没有存歌手 id，所以按名字在平台上查找歌手；用名字而不是平台 id 做
// 歌单 id，收藏成「我的列表」后同步时也能重新查到。

/// 歌手页歌单 id 的前缀。
const singerListIdPrefix = 'singer__';

/// 是否为歌手页的歌单 id。
bool isSingerListId(String id) => id.startsWith(singerListIdPrefix);

String _nameOf(String listId) => listId.substring(singerListIdPrefix.length);

/// 把歌曲的歌手字段拆成单个歌手。各平台解析时都用「、」连接多个歌手，这里也兼容 `；` 和 `;`。
List<String> splitSingerNames(String? singer) => [
      for (final s in (singer ?? '').split(RegExp(r'[、；;]')))
        if (s.trim().isNotEmpty) s.trim(),
    ];

/// 用哪个平台查歌手：歌曲来自支持歌手接口的在线平台就用它；本地、网盘等歌曲用第一个支持的平台。都不支持时为 null。
String? singerSourceOf(Map musicInfo) {
  final source = musicInfo['source']?.toString() ?? '';
  if (musicSdk[source]?.singer != null) return source;
  for (final s in sources) {
    if (musicSdk[s.id]?.singer != null) return s.id;
  }
  return null;
}

/// 能否从这首歌打开歌手页：有歌手名且有平台支持查歌手。
bool canOpenSinger(Map musicInfo) => splitSingerNames(musicInfo['singer']?.toString()).isNotEmpty && singerSourceOf(musicInfo) != null;

/// 按名字查歌手的结果缓存：source → 名字 → `{id, name, img}`。失败或查不到的不缓存。
final Map<String, Map<String, Future<Map<String, dynamic>?>>> _found = {};

/// 按名字查歌手（同名并发请求共享），查不到时抛「找不到歌手」。
Future<Map<String, dynamic>> _resolve(String source, SingerApi api, String name) async {
  final cache = _found.putIfAbsent(source, () => {});
  final future = cache.putIfAbsent(name, () => api.find(name));
  Map<String, dynamic>? singer;
  try {
    singer = await future;
  } catch (_) {
    cache.remove(name);
    rethrow;
  }
  if (singer == null) {
    cache.remove(name);
    throw Exception(i18n.t('singer_not_found', {'name': name}));
  }
  return singer;
}

/// 以歌单详情的格式返回歌手歌曲第 [page] 页：`{list: [旧格式歌曲], page, limit, total, source, info}`。
Future<Map<String, dynamic>> getSingerListDetail(String source, String listId, int page) async {
  final api = musicSdk[source]?.singer;
  if (api == null) throw Exception('singer not supported: $source');
  final name = _nameOf(listId);
  final singer = await _resolve(source, api, name);
  final result = await api.getSongs(singer['id'].toString(), page);
  final total = result['total'] is num ? result['total'] as num : 0;
  final img = singer['img'] ?? result['img'];
  return {
    'list': result['list'],
    'page': page,
    'limit': api.limit,
    'total': total,
    'source': source,
    'info': {
      'name': singer['name']?.toString().isNotEmpty == true ? singer['name'] : name,
      'img': img,
      'desc': i18n.t('singer_song_count', {'count': '$total'}),
      'author': '',
      'play_count': '',
    },
  };
}

/// 打开 [name] 在 [source] 上的歌手页（复用歌单详情页）。
void pushSingerScreen(String source, String name) {
  navigations.pushSonglistDetailScreenFor({
    'id': '$singerListIdPrefix$name',
    'name': name,
    'source': source,
    'img': null,
    'desc': '',
    'author': '',
    'play_count': '',
  });
}

/// 点歌手名：只有一位歌手时直接打开，多位时先弹出选择。
///
/// [closePlayDetail] 为 true 表示是从「正在播放」页点的，先收起该页再打开歌手页（与 Apple Music 的行为一致）。
Future<void> openSingerOf(BuildContext context, Map musicInfo, {bool closePlayDetail = false}) async {
  final names = splitSingerNames(musicInfo['singer']?.toString());
  final source = singerSourceOf(musicInfo);
  if (names.isEmpty || source == null) return;
  var name = names.first;
  if (names.length > 1) {
    final index = await showIosActionSheet(
      context: context,
      title: i18n.t('singer_choose'),
      actions: [
        for (final n in names) IosAlertAction(n),
        IosAlertAction(i18n.t('cancel'), cancel: true),
      ],
    );
    if (index == null || index >= names.length) return;
    name = names[index];
  }
  final playDetailId = closePlayDetail ? commonState.componentIds[ComponentIds.playDetail] : null;
  if (playDetailId != null) {
    try {
      await navigations.pop(playDetailId);
    } catch (_) {}
  }
  pushSingerScreen(source, name);
}
