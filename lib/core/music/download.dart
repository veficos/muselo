import '../../models/types.dart';
import '../../config/legacy_values.dart';
import 'online.dart' as online;
import 'utils.dart';

// 下载列表项的播放地址、封面与歌词：全部转交给其中保存的在线歌曲信息处理。

/// 下载项里保存的原始在线歌曲信息。
MusicInfo _onlineInfo(DownloadListItem musicInfo) => asMap(asMap(musicInfo['metadata'])['musicInfo']);

/// 返回下载项对应在线歌曲的播放地址。
Future<dynamic> getMusicUrl({
  required DownloadListItem musicInfo,
  required bool isRefresh,
  OnToggleSource onToggleSource = noopToggleSource,
  bool allowToggleSource = true,
}) {
  return online.getMusicUrl(musicInfo: _onlineInfo(musicInfo), isRefresh: isRefresh, onToggleSource: onToggleSource, allowToggleSource: allowToggleSource);
}

/// 返回封面地址，非刷新时优先用已保存的封面。
Future<dynamic> getPicUrl({
  required DownloadListItem musicInfo,
  required bool isRefresh,
  OnToggleSource onToggleSource = noopToggleSource,
}) async {
  if (!isRefresh) {
    final onlineMusicInfo = _onlineInfo(musicInfo);
    final pic = onlineMusicInfo.meta['picUrl'];
    if (legacyTruthy(pic)) return pic;
  }
  return online.getPicUrl(musicInfo: _onlineInfo(musicInfo), isRefresh: isRefresh, onToggleSource: onToggleSource);
}

/// 返回歌词信息，非刷新时优先用本地缓存；在线获取失败统一抛 `failed`。
Future<Map<String, dynamic>> getLyricInfo({
  required DownloadListItem musicInfo,
  required bool isRefresh,
  OnToggleSource onToggleSource = noopToggleSource,
}) async {
  if (!isRefresh) {
    final lyricInfo = await getCachedLyricInfo(_onlineInfo(musicInfo));
    if (lyricInfo != null) return buildLyricInfo(lyricInfo);
  }
  try {
    return await online.getLyricInfo(musicInfo: _onlineInfo(musicInfo), isRefresh: isRefresh, onToggleSource: onToggleSource);
  } catch (_) {
    throw Exception('failed');
  }
}
