import 'dart:convert';

import '../../config/legacy_values.dart';
import '../../utils/legacy_undefined.dart';
import '../../utils/legacy_string.dart' show legacyJsonEqual;

import '../../models/types.dart';
import '../../utils/data.dart' as data;
import '../../utils/fs.dart';
import '../../utils/local_media_metadata.dart' as metadata;
import '../../utils/music.dart';
import '../list.dart';
import 'utils.dart';

// 本地歌曲的播放地址、封面与歌词：优先用文件本身（及内嵌标签），取不到时按歌名歌手到在线音源换源查找。

/// 歌曲文件的当前路径；会修正 iOS 容器路径变化后的旧路径。
dynamic _filePath(MusicInfo m) {
  final path = legacyProperty(legacyProperty(m, 'meta'), 'filePath');
  return path is String ? currentLocalPath(path) : path;
}

/// 模拟 JS 的 `name.includes('-')`，非字符串/数组时抛与 JS 相同的错误。
bool _includesHyphen(dynamic name) {
  if (name is String) return name.contains('-');
  if (name is List) return name.contains('-');
  throw ArgumentError('name.includes is not a function');
}

/// 依次尝试多种关键词到在线音源换源，交给 [handler] 处理，第一个成功的结果即返回：
///
/// 1. 原歌名 + 歌手；
/// 2. 歌名含 `-` 时拆成「歌名-歌手」，再反过来「歌手-歌名」；
/// 3. 文件名（去扩展名）与歌名不同时，按同样规则拆分文件名，或整个文件名当歌名。
///
/// 全部失败时抛 `source not found`。
Future<T> _getOtherSourceByLocal<T>(MusicInfo musicInfo, Future<T> Function(List<MusicInfo> infos) handler) async {
  var result = await getOtherSource(musicInfo);
  if (result.isNotEmpty) {
    try {
      return await handler(result);
    } catch (_) {}
  }
  final musicName = legacyProperty(musicInfo, 'name');
  if (_includesHyphen(musicName)) {
    final parts = (musicName as String).split('-').map(legacyTrim).toList();
    final name = parts[0];
    final singer = parts[1];
    result = await getOtherSource(legacySongCopy(musicInfo, {'name': name, 'singer': singer}), true);
    if (result.isNotEmpty) {
      try {
        return await handler(result);
      } catch (_) {}
    }
    result = await getOtherSource(legacySongCopy(musicInfo, {'name': singer, 'singer': name}), true);
    if (result.isNotEmpty) {
      try {
        return await handler(result);
      } catch (_) {}
    }
  }
  final filePath = _filePath(musicInfo);
  dynamic fileName;
  try {
    fileName = legacyProperty(await statInfo(filePath), 'name');
  } catch (_) {
    fileName = null;
  }
  if (legacyNullish(fileName)) {
    fileName = (filePath as String).split(RegExp(r'/|\\')).last;
  }
  if (legacyTruthy(fileName)) {
    if (fileName is! String) throw ArgumentError('fileName.substring is not a function');
    final dot = fileName.lastIndexOf('.');
    fileName = fileName.substring(0, dot < 0 ? 0 : dot);
    if (!legacyJsonEqual(fileName, musicName)) {
      if (fileName.contains('-')) {
        final parts = fileName.split('-').map(legacyTrim).toList();
        final name = parts[0];
        final singer = parts[1];
        result = await getOtherSource(legacySongCopy(musicInfo, {'name': name, 'singer': singer}), true);
        if (result.isNotEmpty) {
          try {
            return await handler(result);
          } catch (_) {}
        }
        result = await getOtherSource(legacySongCopy(musicInfo, {'name': singer, 'singer': name}), true);
      } else {
        result = await getOtherSource(legacySongCopy(musicInfo, {'name': fileName, 'singer': ''}), true);
      }
      if (result.isNotEmpty) {
        try {
          return await handler(result);
        } catch (_) {}
      }
    }
  }
  throw Exception('source not found');
}

/// 返回播放地址：非刷新时直接用本地文件；文件不可用时用缓存/在线换源得到的地址
/// （[allowToggleSource] 为 false 时不进一步按关键词换源）。
Future<dynamic> getMusicUrl({
  required MusicInfo musicInfo,
  required bool isRefresh,
  OnToggleSource onToggleSource = noopToggleSource,
  bool allowToggleSource = true,
}) async {
  if (!isRefresh) {
    final path = await getLocalFilePath(musicInfo);
    if (path.isNotEmpty) return path;
  }

  try {
    final r = await getOnlineOtherSourceMusicUrlByLocal(musicInfo, isRefresh);
    if (!r.isFromCache) data.saveMusicUrl(musicInfo, r.quality, r.url);
    return r.url;
  } catch (_) {}

  if (!allowToggleSource) throw Exception('failed');

  onToggleSource();
  return _getOtherSourceByLocal(musicInfo, (otherSource) async {
    final r = await getOnlineOtherSourceMusicUrl(musicInfos: [...otherSource], onToggleSource: onToggleSource, isRefresh: isRefresh);
    if (!r.isFromCache) data.saveMusicUrl(r.musicInfo, r.quality, r.url);
    return r.url;
  });
}

/// 返回封面：非刷新时依次用文件内嵌封面、已保存的封面地址，再到在线音源换源查找。
/// [skipFilePic] 为 true 时跳过前两步。
Future<dynamic> getPicUrl({
  required MusicInfo musicInfo,
  dynamic listId,
  required bool isRefresh,
  bool skipFilePic = false,
  OnToggleSource onToggleSource = noopToggleSource,
}) async {
  if (!isRefresh && !skipFilePic) {
    final filePath = _filePath(musicInfo);
    String? pic;
    try {
      pic = await metadata.readPic(filePath);
    } catch (_) {
      pic = null;
    }
    if (pic != null && pic.isNotEmpty) {
      // 内嵌封面被提取成本地文件时返回绝对路径，补上 file:// 才能当作图片地址
      if (pic.startsWith('/')) pic = 'file://$pic';
      return pic;
    }
    final picUrl = legacyProperty(legacyProperty(musicInfo, 'meta'), 'picUrl');
    if (legacyTruthy(picUrl)) return picUrl;
  }

  try {
    return (await getOnlineOtherSourcePicByLocal(musicInfo)).url;
  } catch (_) {}

  onToggleSource();
  return _getOtherSourceByLocal(musicInfo, (otherSource) async {
    final r = await getOnlineOtherSourcePicUrl(musicInfos: [...otherSource], onToggleSource: onToggleSource, isRefresh: isRefresh);
    if (legacyTruthy(listId)) {
      musicInfo.meta['picUrl'] = r.url;
      updateListMusics([
        {'id': listId, 'musicInfo': musicInfo}
      ]);
    }
    return r.url;
  });
}

/// 解析歌词文本，返回 `{lyric, tlyric?, rlyric?, muselolyric?}`。
///
/// 文本里可内嵌一个 `[awlrc:lrc:<base64>,tlrc:<base64>,...]` 标签携带逐字/翻译/罗马音歌词；
/// 标签被移除后的其余部分作为普通歌词。格式校验不通过的条目会被丢弃。
Map<String, dynamic> parseLyric(String lrc) {
  bool verifyAwlrc(String lrc) => RegExp(r'(?:^|\s*)\[\d+:\d+(?:\.\d+)]<\d+,\d+>.+$', multiLine: true).hasMatch(lrc);
  bool verifylrc(String lrc) => RegExp(r'(?:^|\s*)\[\d+:\d+(?:\.\d+)].+$', multiLine: true).hasMatch(lrc);
  final lrcTags = <String, (String, bool Function(String))>{
    'awlrc': ('muselolyric', verifyAwlrc),
    'lrc': ('lyric', verifylrc),
    'tlrc': ('tlyric', verifylrc),
    'rlrc': ('rlyric', verifylrc),
  };
  final tagRxp = RegExp(r'(?:^|\n\s*)\[awlrc:([^\]]+)]', caseSensitive: false);
  final lrcRxp = RegExp(r'^(lrc|awlrc|tlrc|rlrc):([^,]+)$', caseSensitive: false);
  Map<String, dynamic> parse(String content) {
    final lyricInfo = <String, dynamic>{};
    for (final l in legacyTrim(content).split(',')) {
      final result = lrcRxp.firstMatch(legacyTrim(l));
      if (result == null) continue;
      final target = lrcTags[result[1]!.toLowerCase()];
      if (target == null) continue;
      final d = legacyTrim(_base64Text(result[2]!));
      if (target.$2(d)) lyricInfo[target.$1] = d;
    }
    return lyricInfo;
  }

  var parsedInfo = <String, dynamic>{};
  final lyric = legacyTrim(lrc.replaceFirstMapped(tagRxp, (m) {
    parsedInfo = parse(m[1]!);
    return '';
  }));
  return {'lyric': lyric, ...parsedInfo};
}

/// 读取文件内嵌的歌词并解析，没有时返回 null。
Future<Map<String, dynamic>?> _getMusicFileLyric(dynamic filePath) async {
  String? lyric;
  try {
    lyric = await metadata.readLyric(filePath);
  } catch (_) {
    lyric = null;
  }
  if (lyric == null || lyric.isEmpty) return null;
  return parseLyric(lyric);
}

/// 返回歌词信息：非刷新时依次用文件内嵌歌词、本地歌词缓存，再到在线音源换源查找。
/// [skipFileLyric] 为 true 时跳过前两步。
Future<Map<String, dynamic>> getLyricInfo({
  required MusicInfo musicInfo,
  bool skipFileLyric = false,
  required bool isRefresh,
  OnToggleSource onToggleSource = noopToggleSource,
}) async {
  if (!isRefresh && !skipFileLyric) {
    final rawlrcInfo = await _getMusicFileLyric(_filePath(musicInfo));
    if (rawlrcInfo != null) return buildLyricInfo(rawlrcInfo);

    final lyricInfo = await getCachedLyricInfo(musicInfo);
    if (lyricInfo != null && (lyricInfo['lyric']?.toString() ?? '').isNotEmpty) return buildLyricInfo(lyricInfo);
  }

  try {
    final r = await getOnlineOtherSourceLyricByLocal(musicInfo, isRefresh);
    if (!r.isFromCache) data.saveLyric(musicInfo, r.lyricInfo);
    return await buildLyricInfo(r.lyricInfo);
  } catch (_) {}

  onToggleSource();
  return _getOtherSourceByLocal(musicInfo, (otherSource) async {
    final r = await getOnlineOtherSourceLyricInfo(musicInfos: [...otherSource], onToggleSource: onToggleSource, isRefresh: isRefresh);
    data.saveLyric(musicInfo, r.lyricInfo);
    if (r.isFromCache) return buildLyricInfo(r.lyricInfo);
    data.saveLyric(r.musicInfo, r.lyricInfo);
    return buildLyricInfo(r.lyricInfo);
  });
}

/// 解码标签里的 base64 文本：容忍 URL 安全字符、缺失的补位和夹杂的空白；无法解码时返回空串。
String _base64Text(String text) {
  var clean = text.split('=').first.replaceAll(RegExp(r'[^+/0-9A-Za-z_-]'), '').replaceAll('-', '+').replaceAll('_', '/');
  if (clean.length % 4 == 1) clean = clean.substring(0, clean.length - 1);
  try {
    return utf8.decode(base64.decode(base64.normalize(clean)), allowMalformed: true);
  } on FormatException {
    return '';
  }
}
