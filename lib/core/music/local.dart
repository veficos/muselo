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

dynamic _filePath(MusicInfo m) {
  final path = legacyProperty(legacyProperty(m, 'meta'), 'filePath');
  return path is String ? currentLocalPath(path) : path;
}

bool _includesHyphen(dynamic name) {
  if (name is String) return name.contains('-');
  if (name is List) return name.contains('-');
  throw ArgumentError('name.includes is not a function');
}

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

/// 解析内嵌 [awlrc:...] 标签的歌词文件，返回 Muselo.Music.LyricInfo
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

/// 标签里的 base64 文本：容忍 URL 安全字符、缺失补位和夹杂的空白；坏数据得到空串。
String _base64Text(String text) {
  var clean = text.split('=').first.replaceAll(RegExp(r'[^+/0-9A-Za-z_-]'), '').replaceAll('-', '+').replaceAll('_', '/');
  if (clean.length % 4 == 1) clean = clean.substring(0, clean.length - 1);
  try {
    return utf8.decode(base64.decode(base64.normalize(clean)), allowMalformed: true);
  } on FormatException {
    return '';
  }
}
