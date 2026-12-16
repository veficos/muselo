import '../../legacy_buffer.dart' show legacyBufferUtf8;
import '../../legacy_json.dart';
import '../../legacy_undefined.dart' show legacyProperty;
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../legacy_string.dart' show legacyString;

import '../../crypto_utils.dart' show b64Decode;
import '../../index.dart' show decodeName;
import '../../request.dart';
import '../base.dart';
import 'util.dart';

final _headExp = RegExp(r'^.*\[id:\$\w+\]\n');
const _kgHeaders = {
  'KG-RC': '1',
  'KG-THash': 'expand_search_manager.cpp:852736169:451',
  'User-Agent': 'KuGou2012-9020-ExpandSearchManager',
};

String _joinJson(List values, String separator) => values
    .map((value) => value == null ? '' : legacyString(value))
    .join(separator);

Map<String, dynamic> parseLyric(String str) {
  str = str.replaceAll('\r', '');
  if (_headExp.hasMatch(str)) str = str.replaceFirst(_headExp, '');
  final trans = RegExp(r'\[language:([\w=\\/+]+)\]').firstMatch(str);
  List<dynamic>? rlyric;
  List<dynamic>? tlyric;
  if (trans != null) {
    str = str.replaceFirst(RegExp(r'\[language:[\w=\\/+]+\]\n'), '');
    final language = legacyBufferUtf8(b64Decode(trans.group(1)!));
    final json = legacyJsonDecode(language);
    for (final item in json['content'] as List) {
      switch (item['type']) {
        case 0:
          rlyric = (item['lyricContent'] as List?)?.toList();
          break;
        case 1:
          tlyric = (item['lyricContent'] as List?)?.toList();
          break;
      }
    }
  }
  var i = 0;
  final lineRxp = RegExp(r'\[((\d+),\d+)\].*');
  var muselolyric = str.replaceAllMapped(lineRxp, (m) {
    final line = m.group(0)!;
    var time = int.parse(m.group(2)!);
    final ms = (time % 1000).toString().padLeft(3, '0');
    final total = time ~/ 1000;
    final mm = (total ~/ 60).toString().padLeft(2, '0');
    final ss = (total % 60).toString().padLeft(2, '0');
    final timeStr = '$mm:$ss.$ms';
    for (final translated in [rlyric, tlyric]) {
      if (translated == null) continue;
      final row = i < translated.length ? translated[i] : null;
      final words = row == null ? '' : _joinJson(row as List, '');
      if (i == translated.length) translated.add(null);
      translated[i] = '[$timeStr]$words';
    }
    i++;
    return line.replaceFirst(m.group(1)!, timeStr);
  });
  muselolyric = muselolyric.replaceAllMapped(
    RegExp(r'<(\d+,\d+),\d+>'),
    (m) => '<${m.group(1)}>',
  );
  muselolyric = decodeName(muselolyric);
  final lyric = muselolyric.replaceAll(RegExp(r'<\d+,\d+>'), '');
  return {
    'lyric': lyric,
    'tlyric': decodeName(tlyric == null ? '' : _joinJson(tlyric, '\n')),
    'rlyric': decodeName(rlyric == null ? '' : _joinJson(rlyric, '\n')),
    'muselolyric': muselolyric,
  };
}

int getIntv(String? interval) {
  if (interval == null || interval.isEmpty) return 0;
  final arr = interval.split(':');
  var intv = 0;
  var unit = 1;
  while (arr.isNotEmpty) {
    intv += (int.tryParse(arr.removeLast()) ?? 0) * unit;
    unit *= 60;
  }
  return intv;
}

Future<Map<String, dynamic>?> searchLyric(
  String name,
  dynamic hash,
  dynamic time, [
  int tryNum = 0,
]) async {
  final r = await httpFetch(
    'http://lyrics.kugou.com/search?ver=1&man=yes&client=pc&keyword=${Uri.encodeComponent(name)}&hash=$hash&timelength=$time&lrctxt=1',
    RequestOptions(headers: {..._kgHeaders}),
  ).promise;
  if (r.statusCode != 200) {
    if (tryNum > 5) throw Exception('歌词获取失败');
    return searchLyric(name, hash, time, tryNum + 1);
  }
  final candidates = r.body['candidates'] as List? ?? const [];
  if (candidates.isNotEmpty) {
    final info = candidates[0];
    return {
      'id': info['id'],
      'accessKey': info['accesskey'],
      'fmt': ('${info['krctype']}' == '1' && '${info['contenttype']}' != '1')
          ? 'krc'
          : 'lrc',
    };
  }
  return null;
}

Future<Map<String, dynamic>> getLyricDownload(
  dynamic id,
  dynamic accessKey,
  String fmt, [
  int tryNum = 0,
]) async {
  final r = await httpFetch(
    'http://lyrics.kugou.com/download?ver=1&client=pc&id=$id&accesskey=$accessKey&fmt=$fmt&charset=utf8',
    RequestOptions(headers: {..._kgHeaders}),
  ).promise;
  if (r.statusCode != 200) {
    if (tryNum > 5) throw Exception('歌词获取失败');
    return _getLyric(id).promise;
  }
  switch (r.body['fmt']) {
    case 'krc':
      return parseLyric(await decodeLyric('${r.body['content']}'));
    case 'lrc':
      return {
        'lyric': legacyBufferUtf8(b64Decode('${r.body['content']}')),
        'tlyric': '',
        'rlyric': '',
        'muselolyric': '',
      };
    default:
      throw Exception('未知歌词格式: ${r.body['fmt']}');
  }
}

CancelableResult<Map<String, dynamic>> getLyric(
  Map<String, dynamic> songInfo,
) => _getLyric(songInfo);

CancelableResult<Map<String, dynamic>> _getLyric(dynamic songInfo) {
  final rawTime = legacyProperty(songInfo, '_interval');
  final interval = legacyProperty(songInfo, 'interval');
  final time = legacyTruthy(rawTime)
      ? rawTime
      : getIntv(legacyTruthy(interval) ? interval as String : null);
  final promise =
      searchLyric(
        legacyString(legacyProperty(songInfo, 'name')),
        legacyProperty(songInfo, 'hash'),
        time,
      ).then((result) {
        if (result == null) throw Exception('Get lyric failed');
        return getLyricDownload(
          result['id'],
          result['accessKey'],
          result['fmt'] as String,
        );
      });
  return CancelableResult(promise);
}
