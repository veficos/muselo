import 'dart:typed_data';

import '../../index.dart' show decodeName;
import '../../request.dart';
import '../../legacy_string.dart' show legacyString;
import '../base.dart';
import 'util.dart';

final _timeExp = RegExp(r'^\[([\d:.]*)\]{1}');
final _existTimeExp = RegExp(r'\[\d{1,2}:.*\d{1,4}]');
final _lyricxTag = RegExp(r'^<-?\d+,-?\d+>');

class _LrcItem {
  String time;
  final String text;
  _LrcItem(this.time, this.text);
}

({List<_LrcItem> lrc, List<_LrcItem> lrcT}) _sortLrcArr(List<_LrcItem> arr) {
  final lrcSet = <String>{};
  final lrc = <_LrcItem>[];
  final lrcT = <_LrcItem>[];
  var isLyricx = false;
  for (final item in arr) {
    if (lrcSet.contains(item.time)) {
      if (lrc.length < 2) continue;
      final tItem = lrc.removeLast();
      tItem.time = lrc.last.time;
      lrcT.add(tItem);
      lrc.add(item);
    } else {
      lrc.add(item);
      lrcSet.add(item.time);
    }
    if (!isLyricx && _lyricxTag.hasMatch(item.text)) isLyricx = true;
  }
  if (!isLyricx &&
      lrcT.length > lrc.length * 0.3 &&
      lrc.length - lrcT.length > 6)
    throw Exception('failed');
  return (lrc: lrc, lrcT: lrcT);
}

String _transformLrc(List<String> tags, List<_LrcItem> lrclist) =>
    '${tags.join('\n')}\n${lrclist.map((l) => '[${l.time}]${l.text}\n').join('')}';

Map<String, dynamic> _parseLrc(String lrc) {
  final lines = lrc.split(RegExp(r'\r\n|\r|\n'));
  final tags = <String>[];
  final lrcArr = <_LrcItem>[];
  for (final raw in lines) {
    final line = raw.trim();
    final result = _timeExp.firstMatch(line);
    if (result != null) {
      final text = line.replaceFirst(_timeExp, '').trim();
      var time = result.group(1)!;
      if (RegExp(r'\.\d\d$').hasMatch(time)) time += '0';
      lrcArr.add(_LrcItem(time, text));
    } else if (LrcTools.rxps.tagLine.hasMatch(line)) {
      tags.add(line);
    }
  }
  final info = _sortLrcArr(lrcArr);
  return {
    'lyric': decodeName(_transformLrc(tags, info.lrc)),
    'tlyric': info.lrcT.isNotEmpty
        ? decodeName(_transformLrc(tags, info.lrcT))
        : '',
  };
}

CancelableResult<Map<String, dynamic>> getLyric(
  Map<String, dynamic> musicInfo, [
  bool isGetLyricx = true,
]) {
  final requestObj = httpFetch(
    'http://mlyric.kuwo.cn/mobi.s?f=web&type=lyric&lrcx=${isGetLyricx ? 1 : 0}&rid=${legacyString(musicInfo['songmid'])}&encode=utf8',
    RequestOptions(binary: true, cache: false),
  );
  final promise = requestObj.promise.then((resp) async {
    if (resp.statusCode != 200) throw Exception('${resp.statusCode}');
    final lrcText = await decodeLyric(
      lrcBuffer: resp.body as Uint8List,
      isGetLyricx: isGetLyricx,
    );
    Map<String, dynamic> lrcInfo;
    try {
      lrcInfo = _parseLrc(lrcText);
    } catch (_) {
      throw Exception('Get lyric failed');
    }
    if ((lrcInfo['tlyric'] as String).isNotEmpty)
      lrcInfo['tlyric'] = (lrcInfo['tlyric'] as String).replaceAll(
        LrcTools.rxps.wordTimeAll,
        '',
      );
    try {
      lrcInfo['muselolyric'] = LrcTools.parse(lrcInfo['lyric'] as String);
    } catch (_) {
      lrcInfo['muselolyric'] = '';
    }
    lrcInfo['lyric'] = (lrcInfo['lyric'] as String).replaceAll(
      LrcTools.rxps.wordTimeAll,
      '',
    );
    if (!_existTimeExp.hasMatch(lrcInfo['lyric'] as String))
      throw Exception('Get lyric failed');
    return lrcInfo;
  });
  return CancelableResult(promise, requestObj.cancelHttp);
}
