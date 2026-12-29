import '../../models/types.dart';
import '../online_download.dart' show onlineDownloadedPath;
import 'cloud.dart' as cloud;
import 'download.dart' as download;
import 'local.dart' as local;
import 'online.dart' as online;
import 'utils.dart';

export 'utils.dart' show OnToggleSource;

// 播放地址、封面、歌词的统一入口：按歌曲类型分派到下载项、网盘、本地、在线四种实现。
// 带 `progress` 字段的是下载列表项，其余按 source 区分。

/// 获取播放地址。[musicInfo] 可以是歌曲信息或下载列表项；[isRefresh] 为 true 时跳过缓存。
///
/// [allowToggleSource] 控制取不到时是否换源，换源时通过 [onToggleSource] 通知。
Future<dynamic> getMusicUrl({
  required Map<String, dynamic> musicInfo,
  bool isRefresh = false,
  OnToggleSource? onToggleSource,
  bool allowToggleSource = true,
}) {
  final onToggle = onToggleSource ?? noopToggleSource;
  if (musicInfo.containsKey('progress')) {
    return download.getMusicUrl(musicInfo: musicInfo, isRefresh: isRefresh, onToggleSource: onToggle, allowToggleSource: allowToggleSource);
  } else if (musicInfo.source == 'cloud') {
    return cloud.getMusicUrl(musicInfo: musicInfo, isRefresh: isRefresh, onToggleSource: onToggle, allowToggleSource: allowToggleSource);
  } else if (musicInfo.source == 'local') {
    return local.getMusicUrl(musicInfo: musicInfo, isRefresh: isRefresh, onToggleSource: onToggle, allowToggleSource: allowToggleSource);
  } else {
    // 已下载到本机的在线歌曲直接播放本地文件
    return onlineDownloadedPath(musicInfo).then((local) =>
        local ?? online.getMusicUrl(musicInfo: musicInfo, isRefresh: isRefresh, onToggleSource: onToggle, allowToggleSource: allowToggleSource));
  }
}

/// 获取封面地址；给了 [listId] 时会把新取到的封面写回列表。
Future<dynamic> getPicPath({required Map<String, dynamic> musicInfo, dynamic listId}) {
  if (musicInfo.containsKey('progress')) {
    return download.getPicUrl(musicInfo: musicInfo, isRefresh: false);
  } else if (musicInfo.source == 'cloud') {
    return cloud.getPicUrl(musicInfo: musicInfo, isRefresh: false, listId: listId);
  } else if (musicInfo.source == 'local') {
    return local.getPicUrl(musicInfo: musicInfo, isRefresh: false, listId: listId);
  } else {
    return online.getPicUrl(musicInfo: musicInfo, isRefresh: false, listId: listId);
  }
}

/// 获取歌词信息，返回 `{lyric, tlyric, rlyric, muselolyric, rawlrcInfo: {lyric, tlyric, rlyric, muselolyric}}`。
Future<Map<String, dynamic>> getLyricInfo({required Map<String, dynamic> musicInfo}) {
  if (musicInfo.containsKey('progress')) {
    return download.getLyricInfo(musicInfo: musicInfo, isRefresh: false);
  } else if (musicInfo.source == 'cloud') {
    return cloud.getLyricInfo(musicInfo: musicInfo, isRefresh: false);
  } else if (musicInfo.source == 'local') {
    return local.getLyricInfo(musicInfo: musicInfo, isRefresh: false);
  } else {
    return online.getLyricInfo(musicInfo: musicInfo, isRefresh: false);
  }
}
