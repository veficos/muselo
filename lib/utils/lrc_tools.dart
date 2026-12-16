import 'dart:convert';

import '../config/legacy_values.dart' show legacyTrim;

final RegExp _timeFieldExp = RegExp(r'^(?:\[[\d:.]+\])+');
final RegExp _timeExp = RegExp(r'\d{1,3}(:\d{1,3}){0,2}(?:\.\d{1,3})');
final RegExp _lineSplitRxp = RegExp(r'\r\n|\n|\r');

String _formatTimeLabel(String label) {
  return label
      .replaceFirstMapped(RegExp(r'^0+(\d+)'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r':0+(\d+)'), (m) => ':${m[1]}')
      .replaceFirstMapped(RegExp(r'\.0+(\d+)'), (m) => '.${m[1]}');
}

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

/// lrcData: Muselo.Music.LyricInfo {lyric, tlyric?, rlyric?, muselolyric?}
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
