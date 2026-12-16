import '../../models/types.dart';
import '../online_download.dart' show onlineDownloadedPath;
import 'cloud.dart' as cloud;
import 'download.dart' as download;
import 'local.dart' as local;
import 'online.dart' as online;
import 'utils.dart';

export 'utils.dart' show OnToggleSource;

/// musicInfo: Muselo.Music.MusicInfo | Muselo.Download.ListItem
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

/// 返回 Muselo.Player.LyricInfo {lyric, tlyric, rlyric, muselolyric, rawlrcInfo: {lyric, tlyric, rlyric, muselolyric}}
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
