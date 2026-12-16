import '../../models/types.dart';
import '../../config/legacy_values.dart';
import 'online.dart' as online;
import 'utils.dart';

MusicInfo _onlineInfo(DownloadListItem musicInfo) => asMap(asMap(musicInfo['metadata'])['musicInfo']);

Future<dynamic> getMusicUrl({
  required DownloadListItem musicInfo,
  required bool isRefresh,
  OnToggleSource onToggleSource = noopToggleSource,
  bool allowToggleSource = true,
}) {
  return online.getMusicUrl(musicInfo: _onlineInfo(musicInfo), isRefresh: isRefresh, onToggleSource: onToggleSource, allowToggleSource: allowToggleSource);
}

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
