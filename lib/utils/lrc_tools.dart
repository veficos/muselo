import 'dart:convert';

import '../config/legacy_values.dart' show legacyTrim;

final RegExp _timeFieldExp = RegExp(r'^(?:\[[\d:.]+\])+');
final RegExp _timeExp = RegExp(r'\d{1,3}(:\d{1,3}){0,2}(?:\.\d{1,3})');
final RegExp _lineSplitRxp = RegExp(r'\r\n|\n|\r');

// 规范化时间标签（去掉各段前导零），使 [00:01.50] 与 [0:1.50] 能对上。
String _formatTimeLabel(String label) {
  return label
      .replaceFirstMapped(RegExp(r'^0+(\d+)'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r':0+(\d+)'), (m) => ':${m[1]}')
      .replaceFirstMapped(RegExp(r'\.0+(\d+)'), (m) => '.${m[1]}');
}

// 只保留翻译 / 罗马音歌词中时间标签与原歌词对得上的行，多余的标签被删掉，避免出现原文没有的孤立行。
String _filterExtendedLyricLabel(
  Set<String> lrcTimeLabels,
  String extendedLyric,
) {
  final extendedLines = extendedLyric.split(_lineSplitRxp);
  final lines = <String>[];
  for (final raw in extendedLines) {
    var line = legacyTrim(raw);
    final result = _timeFieldExp.firstMatch(line);
    if (result == null) continue;
    final timeField = result[0]!;
    final text = legacyTrim(line.replaceAll(_timeFieldExp, ''));
    if (text.isEmpty) continue;
    final times = _timeExp.allMatches(timeField).map((m) => m[0]!).toList();
    if (times.isEmpty) continue;
    final newTimes = times
        .where((time) => lrcTimeLabels.contains(_formatTimeLabel(time)))
        .toList();
    if (newTimes.length != times.length) {
      if (newTimes.isEmpty) continue;
      line = '[${newTimes.join('][')}]$text';
    }
    lines.add(line);
  }
  return lines.join('\n');
}

Set<String> _parseLrcTimeLabel(String lrc) {
  final lines = lrc.split(_lineSplitRxp);
  final linesSet = <String>{};
  for (final raw in lines) {
    final line = legacyTrim(raw);
    final result = _timeFieldExp.firstMatch(line);
    if (result == null) continue;
    final timeField = result[0]!;
    final text = legacyTrim(line.replaceAll(_timeFieldExp, ''));
    if (text.isEmpty) continue;
    for (final m in _timeExp.allMatches(timeField)) {
      linesSet.add(_formatTimeLabel(m[0]!));
    }
  }
  return linesSet;
}

String _b64(String s) => base64.encode(utf8.encode(legacyTrim(s)));

// 把各类歌词 base64 后打包进一行 [awlrc:...] 扩展标签，供支持的播放器还原。
String _buildAwlyric(Map<String, dynamic> lrcData) {
  final lrc = <String>[];
  String? str(String k) {
    final v = lrcData[k];
    return v is String && v.isNotEmpty ? v : null;
  }

  if (str('lyric') != null) lrc.add('lrc:${_b64(str('lyric')!)}');
  if (str('tlyric') != null) lrc.add('tlrc:${_b64(str('tlyric')!)}');
  if (str('rlyric') != null) lrc.add('rlrc:${_b64(str('rlyric')!)}');
  if (str('muselolyric') != null) lrc.add('awlrc:${_b64(str('muselolyric')!)}');
  return lrc.isNotEmpty ? '[awlrc:${lrc.join(',')}]' : '';
}

/// 生成下载时写入的歌词文本：在原歌词后按开关追加翻译、罗马音歌词（只保留与原歌词时间对得上的行），
/// 以及打包全部歌词的 awlrc 扩展标签。
/// [lrcData] 为歌词信息 {lyric, tlyric?, rlyric?, muselolyric?}；没有任何扩展歌词时原样返回 lyric。
String buildLyrics(
  Map<String, dynamic> lrcData,
  bool downloadAwlrc,
  bool downloadTlrc,
  bool downloadRlrc,
) {
  final lyric = lrcData['lyric']?.toString() ?? '';
  final tlyric = lrcData['tlyric']?.toString() ?? '';
  final rlyric = lrcData['rlyric']?.toString() ?? '';
  final muselolyric = lrcData['muselolyric']?.toString() ?? '';
  if (tlyric.isEmpty && rlyric.isEmpty && muselolyric.isEmpty) return lyric;

  final lrcTimeLabels = _parseLrcTimeLabel(lyric);

  var lrc = lyric;
  if (downloadTlrc && tlyric.isNotEmpty) {
    lrc =
        '${legacyTrim(lrc)}\n\n${_filterExtendedLyricLabel(lrcTimeLabels, tlyric)}\n';
  }
  if (downloadRlrc && rlyric.isNotEmpty) {
    lrc =
        '${legacyTrim(lrc)}\n\n${_filterExtendedLyricLabel(lrcTimeLabels, rlyric)}\n';
  }
  if (downloadAwlrc) {
    final awlrc = _buildAwlyric(lrcData);
    if (awlrc.isNotEmpty) lrc = '${legacyTrim(lrc)}\n\n$awlrc\n';
  }
  return lrc;
}
