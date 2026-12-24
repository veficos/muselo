import '../../models/types.dart';
import '../../config/legacy_values.dart';
import '../../store/setting/state.dart';
import '../../utils/data.dart' as data;
import '../list.dart';
import 'url_cache.dart';
import 'utils.dart';

Future<dynamic> getMusicUrl({
  required MusicInfo musicInfo,
  required bool isRefresh,
  bool allowToggleSource = true,
  OnToggleSource onToggleSource = noopToggleSource,
}) async {
  final targetQuality = getPlayQuality(settingState.setting['player.playQuality'].toString(), musicInfo);
  if (!isRefresh) {
    // 过期的地址不再拿去播放（以前要等播放出错、再刷新地址，常卡住好几秒甚至跳过）
    final cachedUrl = await getUsableCachedMusicUrl(musicInfo, targetQuality);
    if (cachedUrl.isNotEmpty) return cachedUrl;
  }

  final r = await handleGetOnlineMusicUrl(
      musicInfo: musicInfo, onToggleSource: onToggleSource, isRefresh: isRefresh, allowToggleSource: allowToggleSource);
  if (r.musicInfo['id'] != musicInfo['id'] && !r.isFromCache) data.saveMusicUrl(r.musicInfo, r.quality, r.url);
  // 从缓存取到的地址不重存：重存会刷新保存时间，让快过期的地址看起来是新的
  if (!r.isFromCache) data.saveMusicUrl(musicInfo, r.quality, r.url);
  return r.url;
}

Future<dynamic> getPicUrl({
  required MusicInfo musicInfo,
  dynamic listId,
  required bool isRefresh,
  bool allowToggleSource = true,
  OnToggleSource onToggleSource = noopToggleSource,
}) async {
  final picUrl = musicInfo.meta['picUrl'];
  if (legacyTruthy(picUrl) && !isRefresh) return picUrl;
  final r = await handleGetOnlinePicUrl(musicInfo: musicInfo, onToggleSource: onToggleSource, isRefresh: isRefresh, allowToggleSource: allowToggleSource);
  if (legacyTruthy(listId)) {
    musicInfo.meta['picUrl'] = r.url;
    updateListMusics([
      {'id': listId, 'musicInfo': musicInfo}
    ]);
  }
  return r.url;
}

Future<Map<String, dynamic>> getLyricInfo({
  required MusicInfo musicInfo,
  required bool isRefresh,
  bool allowToggleSource = true,
  OnToggleSource onToggleSource = noopToggleSource,
}) async {
  if (!isRefresh) {
    final lyricInfo = await getCachedLyricInfo(musicInfo);
    if (lyricInfo != null) return buildLyricInfo(lyricInfo);
  }
  final r = await handleGetOnlineLyricInfo(musicInfo: musicInfo, onToggleSource: onToggleSource, isRefresh: isRefresh, allowToggleSource: allowToggleSource);
  if (r.isFromCache) return buildLyricInfo(r.lyricInfo);
  if (r.musicInfo['id'] == musicInfo['id']) {
    data.saveLyric(musicInfo, r.lyricInfo);
  } else {
    data.saveLyric(r.musicInfo, r.lyricInfo);
  }
  return buildLyricInfo(r.lyricInfo);
}
