import '../../models/types.dart';
import '../../config/legacy_values.dart';
import '../../store/setting/state.dart';
import '../../utils/data.dart' as data;
import '../../utils/music_sdk/api_source.dart' show audiobookSources;
import '../list.dart';
import 'url_cache.dart';
import 'utils.dart';

// 在线（平台）歌曲的播放地址、封面与歌词，带本地缓存。有声书平台的歌曲不换源（见 audiobookSources）。

bool _canToggle(MusicInfo musicInfo, bool allowToggleSource) =>
    allowToggleSource && !audiobookSources.contains(musicInfo.source);

/// 返回播放地址。非刷新时优先用仍然有效的缓存地址；新取到的地址按实际音质保存，换源得到的地址
/// 同时也保存到换源后的歌曲名下。
Future<dynamic> getMusicUrl({
  required MusicInfo musicInfo,
  required bool isRefresh,
  bool allowToggleSource = true,
  OnToggleSource onToggleSource = noopToggleSource,
}) async {
  final targetQuality = getPlayQuality(settingState.setting['player.playQuality'].toString(), musicInfo);
  if (!isRefresh) {
    // 只用未过期的缓存地址：以前会先拿过期地址去播，等出错再刷新，常卡住好几秒甚至直接跳过
    final cachedUrl = await getUsableCachedMusicUrl(musicInfo, targetQuality);
    if (cachedUrl.isNotEmpty) return cachedUrl;
  }

  final r = await handleGetOnlineMusicUrl(
      musicInfo: musicInfo, onToggleSource: onToggleSource, isRefresh: isRefresh, allowToggleSource: _canToggle(musicInfo, allowToggleSource));
  if (r.musicInfo['id'] != musicInfo['id'] && !r.isFromCache) data.saveMusicUrl(r.musicInfo, r.quality, r.url);
  // 从缓存取到的地址不重新保存：重存会刷新保存时间，让快过期的地址看起来像是新的
  if (!r.isFromCache) data.saveMusicUrl(musicInfo, r.quality, r.url);
  return r.url;
}

/// 返回封面地址；非刷新时优先用已保存的封面，新取到的封面在给了 [listId] 时写回列表。
Future<dynamic> getPicUrl({
  required MusicInfo musicInfo,
  dynamic listId,
  required bool isRefresh,
  bool allowToggleSource = true,
  OnToggleSource onToggleSource = noopToggleSource,
}) async {
  final picUrl = musicInfo.meta['picUrl'];
  if (legacyTruthy(picUrl) && !isRefresh) return picUrl;
  final r = await handleGetOnlinePicUrl(musicInfo: musicInfo, onToggleSource: onToggleSource, isRefresh: isRefresh, allowToggleSource: _canToggle(musicInfo, allowToggleSource));
  if (legacyTruthy(listId)) {
    musicInfo.meta['picUrl'] = r.url;
    updateListMusics([
      {'id': listId, 'musicInfo': musicInfo}
    ]);
  }
  return r.url;
}

/// 返回歌词信息；非刷新时优先用本地缓存，新取到的歌词按实际来源歌曲缓存。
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
  final r = await handleGetOnlineLyricInfo(musicInfo: musicInfo, onToggleSource: onToggleSource, isRefresh: isRefresh, allowToggleSource: _canToggle(musicInfo, allowToggleSource));
  if (r.isFromCache) return buildLyricInfo(r.lyricInfo);
  if (r.musicInfo['id'] == musicInfo['id']) {
    data.saveLyric(musicInfo, r.lyricInfo);
  } else {
    data.saveLyric(r.musicInfo, r.lyricInfo);
  }
  return buildLyricInfo(r.lyricInfo);
}
