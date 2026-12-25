import '../../models/types.dart';
import '../../utils/audio_tags.dart' show decodeUnknownText;
import '../../utils/data.dart' as data;
import '../../utils/legacy_undefined.dart';
import '../cloud/accounts.dart';
import '../cloud/library.dart';
import '../cloud/relay.dart';
import '../list.dart';
import 'local.dart' show parseLyric;
import 'utils.dart';

// 网盘歌曲的播放地址、封面与歌词。
// 已下载时播放本地文件，否则经本机中转边下边播。歌词优先用网盘里的同名 .lrc，其次是本地歌词缓存；
// 封面与歌词都可以按歌名歌手到在线音源查找。

/// 取歌曲的网盘元数据（账号、文件 id、文件名、歌词文件等），不是网盘歌曲时抛异常。
Map<String, dynamic> _meta(MusicInfo musicInfo) {
  final c = cloudMetaOf(musicInfo);
  if (c == null) throw Exception('not a cloud song');
  return c;
}

/// 返回网盘歌曲的播放地址：已下载的本地文件路径，或本机中转地址。账号被删除或登录过期时抛异常。
Future<dynamic> getMusicUrl({
  required MusicInfo musicInfo,
  required bool isRefresh,
  OnToggleSource onToggleSource = noopToggleSource,
  bool allowToggleSource = true,
}) async {
  final c = _meta(musicInfo);
  final account = c['account'] as String, file = c['file'] as String;
  final local = await cloudDownloadedPath(account, file);
  if (local != null) return local;
  await initCloudAccounts();
  final acc = cloudAccountById(account);
  if (acc == null) throw Exception('cloud account removed');
  if (acc.expired) throw Exception('cloud login expired');
  // 先取一次下载地址：失败（未登录、文件已删除）时在这里直接报错，而不是让播放器卡在中转请求上
  await CloudRelay.instance.link(account, file, fresh: isRefresh);
  return CloudRelay.instance.urlFor(account, file, '${c['name']}');
}

/// 返回封面地址：优先用已保存的封面；否则（或刷新时）到在线音源换源查找，给了 [listId] 时写回列表。
Future<dynamic> getPicUrl({
  required MusicInfo musicInfo,
  dynamic listId,
  required bool isRefresh,
  OnToggleSource onToggleSource = noopToggleSource,
}) async {
  final picUrl = legacyProperty(musicInfo.meta, 'picUrl');
  if (!isRefresh && picUrl is String && picUrl.isNotEmpty) return picUrl;
  final otherSource = await getOtherSource(musicInfo);
  if (otherSource.isEmpty) throw Exception('pic not found');
  final r = await getOnlineOtherSourcePicUrl(musicInfos: [...otherSource], onToggleSource: onToggleSource, isRefresh: isRefresh);
  if (listId != null && r.url is String) {
    musicInfo.meta['picUrl'] = r.url;
    updateListMusics([
      {'id': listId, 'musicInfo': musicInfo},
    ]);
  }
  return r.url;
}

/// 返回歌词信息：非刷新时依次尝试网盘同名 .lrc、本地歌词缓存；都没有或刷新时到在线音源查找并缓存。
Future<Map<String, dynamic>> getLyricInfo({
  required MusicInfo musicInfo,
  required bool isRefresh,
  OnToggleSource onToggleSource = noopToggleSource,
}) async {
  final c = _meta(musicInfo);
  if (!isRefresh) {
    final lrc = c['lrc'];
    if (lrc is String) {
      try {
        await initCloudAccounts();
        final account = cloudAccountById(c['account'] as String);
        final drive = account == null ? null : cloudDriveFor(account);
        if (drive != null) {
          final text = decodeUnknownText(await drive.readSmall(lrc));
          if (text.trim().isNotEmpty) return await buildLyricInfo(parseLyric(text));
        }
      } catch (_) {}
    }
    final cached = await getCachedLyricInfo(musicInfo);
    if (cached != null && (cached['lyric']?.toString() ?? '').isNotEmpty) return buildLyricInfo(cached);
  }
  final otherSource = await getOtherSource(musicInfo, isRefresh);
  if (otherSource.isEmpty) throw Exception('lyric not found');
  final r = await getOnlineOtherSourceLyricInfo(musicInfos: [...otherSource], onToggleSource: onToggleSource, isRefresh: isRefresh);
  data.saveLyric(musicInfo, r.lyricInfo);
  return buildLyricInfo(r.lyricInfo);
}
