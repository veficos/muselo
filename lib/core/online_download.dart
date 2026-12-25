import 'dart:async';
import 'dart:io';

import '../models/types.dart';
import '../plugins/storage.dart';
import '../store/setting/state.dart';
import '../utils/log.dart';
import '../utils/music_sdk/index.dart' show sourceMediaHeaders;
import '../utils/tools.dart' show formatMusicName;
import 'cloud/library.dart' show CloudDownloadCancel, CloudDownloadCanceled, fetchSongToFile, songDownloadDir;
import 'cloud/models.dart' show CloudException;
import 'music/online.dart' as online;

// 在线音源（酷我、网易云等）歌曲下载到本机。
// 按「播放音质」设置取播放地址（与播放走同一流程，可能换源），下载到下载目录的 Online 子目录；
// 文件名按「下载文件名」设置，扩展名按文件内容判断，并保存同名 .lrc 歌词。
// 下载记录持久保存，之后播放优先使用本地文件。下载列表界面见 CloudDownloads。

/// 下载记录：下载键 → 本地文件路径。
const _downloadsKey = '@online_downloads';

/// 在线歌曲在下载目录下的子目录名。
const onlineDownloadFolder = 'Online';

/// 下载时使用的移动端浏览器 UA。
const _userAgent = 'Mozilla/5.0 (Linux; Android 10; Pixel 3) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/79.0.3945.79 Mobile Safari/537.36';

/// 是否为可下载的在线歌曲：既不是本地文件，也不是网盘歌曲。
bool isOnlineSong(MusicInfo musicInfo) =>
    musicInfo.id.isNotEmpty && musicInfo.source.isNotEmpty && musicInfo.source != 'local' && musicInfo.source != 'cloud';

/// 在线歌曲在下载列表与下载记录中的唯一键；不是在线歌曲时返回 null。
String? onlineDownloadKeyOf(MusicInfo musicInfo) => isOnlineSong(musicInfo) ? 'online\n${musicInfo.source}\n${musicInfo.id}' : null;

Map<String, String>? _downloads;

Future<Map<String, String>> _loadDownloads() async {
  if (_downloads != null) return _downloads!;
  final raw = await getData<dynamic>(_downloadsKey);
  return _downloads = {
    if (raw is Map)
      for (final e in raw.entries)
        if (e.value is String) '${e.key}': e.value as String,
  };
}

/// 已下载到本机的文件路径；未下载或文件已被删除时返回 null（并清掉失效的记录）。
Future<String?> onlineDownloadedPath(MusicInfo musicInfo) async {
  final key = onlineDownloadKeyOf(musicInfo);
  if (key == null) return null;
  final map = await _loadDownloads();
  final path = map[key];
  if (path == null) return null;
  if (await File(path).exists()) return path;
  map.remove(key);
  unawaited(saveData(_downloadsKey, map));
  return null;
}

/// 本机文件改名后，把指向旧路径的下载记录改指新路径。
Future<void> retargetOnlineDownloadPath(String oldPath, String newPath) async {
  final map = await _loadDownloads();
  var changed = false;
  for (final e in map.entries.toList()) {
    if (e.value == oldPath) {
      map[e.key] = newPath;
      changed = true;
    }
  }
  if (changed) await saveData(_downloadsKey, map);
}

/// 按文件开头的魔数判断音频格式（至少需要前 12 字节）；认不出时返回 null。
String? sniffAudioExt(List<int> head) {
  bool at(int offset, String sig) {
    if (head.length < offset + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (head[offset + i] != sig.codeUnitAt(i)) return false;
    }
    return true;
  }

  if (at(0, 'fLaC')) return 'flac';
  if (at(0, 'ID3')) return 'mp3';
  if (at(0, 'OggS')) return 'ogg';
  if (at(0, 'MAC ')) return 'ape';
  if (at(0, 'RIFF') && at(8, 'WAVE')) return 'wav';
  if (at(4, 'ftyp')) return 'm4a';
  // 0xFFF 帧同步：layer 位为 00 是 ADTS（AAC），否则当作 MPEG 音频（MP3）
  if (head.length >= 2 && head[0] == 0xFF && (head[1] & 0xF6) == 0xF0) return 'aac';
  if (head.length >= 2 && head[0] == 0xFF && (head[1] & 0xE0) == 0xE0) return 'mp3';
  return null;
}

const _audioExts = {'mp3', 'flac', 'm4a', 'aac', 'ogg', 'ape', 'wav', 'wma', 'opus'};

/// 播放地址路径中的已知音频扩展名；没有时返回 null。
String? urlAudioExt(String url) {
  final path = Uri.tryParse(url)?.path ?? '';
  final dot = path.lastIndexOf('.');
  if (dot < 0 || dot < path.lastIndexOf('/')) return null;
  final ext = path.substring(dot + 1).toLowerCase();
  return _audioExts.contains(ext) ? ext : null;
}

/// 下载用的文件名（不含扩展名）：按「下载文件名」设置排列歌名与歌手，非法字符替换为 `_`。
String onlineSongBaseName(MusicInfo musicInfo) {
  final format = settingState.setting['download.fileName']?.toString() ?? '歌名 - 歌手';
  final raw = musicInfo.singer.isEmpty ? musicInfo.name : formatMusicName(format, musicInfo.name, musicInfo.singer);
  final safe = raw.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  return safe.isEmpty ? musicInfo.id : safe;
}

/// 进行中的下载，按下载键去重。
final Map<String, Future<String>> _downloading = {};

/// 下载在线歌曲（及歌词）到本机，返回本地路径。已下载时直接返回；同一首歌同时只下载一次。
///
/// [onProgress] 报告（已接收字节, 总字节）；可通过 [cancel] 取消，取消时抛 [CloudDownloadCanceled]。
Future<String> downloadOnlineSong(MusicInfo musicInfo, {void Function(int received, int total)? onProgress, CloudDownloadCancel? cancel}) {
  final key = onlineDownloadKeyOf(musicInfo);
  if (key == null) return Future.error(const CloudException('not an online song'));
  // whenComplete 的回调不能返回被移除的 Future：whenComplete 会等待它，相当于等待自身，永远不会完成
  return _downloading[key] ??= _download(key, musicInfo, onProgress, cancel).whenComplete(() {
    _downloading.remove(key);
  });
}

Future<String> _download(String key, MusicInfo musicInfo, void Function(int, int)? onProgress, CloudDownloadCancel? cancel) async {
  final done = await onlineDownloadedPath(musicInfo);
  if (done != null) return done;
  final dir = await songDownloadDir(onlineDownloadFolder);
  final base = onlineSongBaseName(musicInfo);

  Future<File> fetch(bool refresh) async {
    final url = '${await online.getMusicUrl(musicInfo: musicInfo, isRefresh: refresh)}';
    if (!url.startsWith('http')) throw const CloudException('no playable url');
    if (cancel?.isCanceled ?? false) throw const CloudDownloadCanceled();
    final target = File('${dir.path}/$base.${urlAudioExt(url) ?? 'mp3'}');
    final headers = {'User-Agent': _userAgent, ...?sourceMediaHeaders(musicInfo.source)};
    await fetchSongToFile(url, headers, target, onProgress: onProgress, cancel: cancel);
    return target;
  }

  File file;
  try {
    file = await fetch(false);
  } on CloudDownloadCanceled {
    rethrow;
  } catch (e) {
    // 缓存的播放地址可能已过期，强制重新取一次地址再下载
    if (cancel?.isCanceled ?? false) throw const CloudDownloadCanceled();
    log.warn('[下载] ${musicInfo.name} 首次下载失败，重新获取地址：$e');
    file = await fetch(true);
  }

  // 地址里看不出格式或扩展名与内容不符时，按文件内容改扩展名
  final head = await file.openRead(0, 16).fold<List<int>>([], (a, b) => a..addAll(b));
  final ext = sniffAudioExt(head);
  if (ext != null && !file.path.toLowerCase().endsWith('.$ext')) {
    final renamed = File('${dir.path}/$base.$ext');
    if (await renamed.exists()) await renamed.delete();
    file = await file.rename(renamed.path);
  }

  try {
    final lyric = await online.getLyricInfo(musicInfo: musicInfo, isRefresh: false);
    final text = '${lyric['lyric'] ?? ''}';
    if (text.trim().isNotEmpty) await File('${dir.path}/$base.lrc').writeAsString(text);
  } catch (e) {
    log.warn('[下载] ${musicInfo.name} 歌词获取失败：$e');
  }

  final map = await _loadDownloads();
  map[key] = file.path;
  await saveData(_downloadsKey, map);
  return file.path;
}
