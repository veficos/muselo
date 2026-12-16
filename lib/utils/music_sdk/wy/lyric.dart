import '../../../config/legacy_values.dart'
    show legacyNumberString, legacyParseInt, legacyTrim;
import '../../legacy_json.dart';
import '../../legacy_string.dart' show legacyJsonNumber, legacyString;

import '../../common.dart' show jsParseInt;
import '../../request.dart';
import '../base.dart';
import '../tx/utils/js_compat.dart';
import 'utils/crypto.dart';

RequestObj _eapiRequest(String url, Object? data) {
  return httpFetch(
    'https://interface3.music.163.com/eapi/song/lyric/v1',
    RequestOptions(
      method: 'post',
      headers: {
        'User-Agent':
            'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/60.0.3112.90 Safari/537.36',
        'origin': 'https://music.163.com',
      },
      form: eapi(url, data),
    ),
  );
}

/// JS parseInt：无法解析时返回 NaN
double _parseIntNaN(dynamic v) => jsParseInt(v)?.toDouble() ?? double.nan;

class _ParseTools {
  final rxpInfo = RegExp(r'^{"');
  final rxpLineTime = RegExp(r'^\[(\d+),\d+\]');
  final rxpWordTime = RegExp(r'\(\d+,\d+,\d+\)');
  final rxpWordTimeAll = RegExp(r'(\(\d+,\d+,\d+\))');
  final rxpTimeMs2 = RegExp(r'\[\d+:\d+\.\d{2}]');
  final rxpTimeMs3 = RegExp(r'\[\d+:\d+\.\d{3}]');
  final _wordTimeItem = RegExp(r'\((\d+),(\d+),\d+\)');

  String msFormat(dynamic timeMsRaw, [bool pad3 = true]) {
    if (timeMsRaw is num && timeMsRaw.isNaN) return '';
    var timeMs = legacyJsonNumber(timeMsRaw).toDouble();
    var ms = legacyNumberString(
      timeMs.remainder(1000),
    ).padLeft(pad3 ? 3 : 2, '0');
    if (!pad3 && ms.length > 2) ms = ms.substring(0, 2);
    timeMs /= 1000;
    final m = legacyNumberString(
      legacyParseInt(legacyNumberString(timeMs / 60)),
    ).padLeft(2, '0');
    timeMs = timeMs.remainder(60);
    final seconds = legacyNumberString(
      legacyParseInt(legacyNumberString(timeMs)),
    ).padLeft(2, '0');
    return '[$m:$seconds.$ms]';
  }

  Map<String, String> parseLyric(List<String> lines) {
    final muselolrcLines = <String>[];
    final lrcLines = <String>[];

    for (var line in lines) {
      line = line.trim();
      final result = rxpLineTime.firstMatch(line);
      if (result == null) {
        if (line.startsWith('[offset')) {
          muselolrcLines.add(line);
          lrcLines.add(line);
        }
        continue;
      }

      final startMsTime = int.parse(result.group(1)!);
      final startTimeStr = msFormat(startMsTime);
      if (startTimeStr.isEmpty) continue;

      final words = line.replaceFirst(rxpLineTime, '');

      lrcLines.add('$startTimeStr${words.replaceAll(rxpWordTimeAll, '')}');

      final timeMatches = rxpWordTimeAll.allMatches(words).toList();
      if (timeMatches.isEmpty) continue;
      final times = timeMatches.map((m) {
        final r = _wordTimeItem.firstMatch(m.group(0)!)!;
        final start = int.parse(r.group(1)!) - startMsTime;
        return '<${start < 0 ? 0 : start},${r.group(2)}>';
      }).toList();
      final wordArr = words.split(rxpWordTime);
      wordArr.removeAt(0);
      final sb = StringBuffer();
      for (var index = 0; index < times.length; index++) {
        sb.write(times[index]);
        sb.write(index < wordArr.length ? wordArr[index] : 'undefined');
      }
      muselolrcLines.add('$startTimeStr$sb');
    }
    return {'lyric': lrcLines.join('\n'), 'muselolyric': muselolrcLines.join('\n')};
  }

  List<String>? parseHeaderInfo(String str) {
    str = legacyTrim(str);
    str = str.replaceAll('\r', '');
    if (str.isEmpty) return null;
    final isPad3 = rxpTimeMs3.hasMatch(str) || !rxpTimeMs2.hasMatch(str);
    final lines = str.split('\n');
    return lines.map((line) {
      if (!rxpInfo.hasMatch(line)) return line;
      try {
        final info = legacyJsonDecode(line) as Map;
        final timeTag = msFormat(
          info.containsKey('t') ? info['t'] : const {},
          isPad3,
        );
        if (timeTag.isEmpty) return '';
        final content = (info['c'] as List)
            .map((item) {
              if (item == null)
                throw const FormatException('Invalid lyric header');
              final value = item is Map ? item['tx'] : null;
              return value == null ? '' : legacyString(value);
            })
            .join('');
        return '$timeTag$content';
      } catch (_) {
        return '';
      }
    }).toList();
  }

  double getIntv(String? interval) {
    if (interval == null || interval.isEmpty) return 0;
    if (!interval.contains('.')) interval += '.0';
    final arr = interval.split(RegExp(r':|\.'));
    while (arr.length < 3) {
      arr.insert(0, '0');
    }
    return _parseIntNaN(arr[0]) * 3600000 +
        _parseIntNaN(arr[1]) * 1000 +
        _parseIntNaN(arr[2]);
  }

  String fixTimeTag(String lrc, String targetlrc) {
    var lrcLines = lrc.split('\n');
    final targetlrcLines = targetlrc.split('\n');
    final timeRxp = RegExp(r'^\[([\d:.]+)\]');
    var temp = <String>[];
    final newLrc = <String>[];
    for (final line in targetlrcLines) {
      final result = timeRxp.firstMatch(line);
      if (result == null) continue;
      final words = line.replaceFirst(timeRxp, '');
      if (words.trim().isEmpty) continue;
      final t1 = getIntv(result.group(1));

      while (lrcLines.isNotEmpty) {
        final lrcLine = lrcLines.removeAt(0);
        final lrcLineResult = timeRxp.firstMatch(lrcLine);
        if (lrcLineResult == null) continue;
        final t2 = getIntv(lrcLineResult.group(1));
        if ((t1 - t2).abs() < 100) {
          final lrc = line
              .replaceFirst(timeRxp, lrcLineResult.group(0)!)
              .trim();
          if (lrc.isEmpty) continue;
          newLrc.add(lrc);
          break;
        }
        temp.add(lrcLine);
      }
      lrcLines = [...temp, ...lrcLines];
      temp = [];
    }
    return newLrc.join('\n');
  }

  Map<String, dynamic> parse(
    String? ylrc,
    String? ytlrc,
    String? yrlrc,
    String? lrc,
    String? tlrc,
    String? rlrc,
  ) {
    final info = <String, dynamic>{
      'lyric': '',
      'tlyric': '',
      'rlyric': '',
      'muselolyric': '',
    };
    if (ylrc != null && ylrc.isNotEmpty) {
      final lines = parseHeaderInfo(ylrc);
      if (lines != null) {
        final result = parseLyric(lines);
        if (ytlrc != null && ytlrc.isNotEmpty) {
          final lines = parseHeaderInfo(ytlrc);
          if (lines != null) {
            info['tlyric'] = fixTimeTag(result['lyric']!, lines.join('\n'));
          }
        }
        if (yrlrc != null && yrlrc.isNotEmpty) {
          final lines = parseHeaderInfo(yrlrc);
          if (lines != null) {
            info['rlyric'] = fixTimeTag(result['lyric']!, lines.join('\n'));
          }
        }

        final timeRxp = RegExp(r'^\[[\d:.]+\]');
        final headers = lines.where((l) => timeRxp.hasMatch(l)).join('\n');
        info['lyric'] = '$headers\n${result['lyric']}';
        info['muselolyric'] = result['muselolyric'];
        return info;
      }
    }
    if (lrc != null && lrc.isNotEmpty) {
      final lines = parseHeaderInfo(lrc);
      if (lines != null) info['lyric'] = lines.join('\n');
    }
    if (tlrc != null && tlrc.isNotEmpty) {
      final lines = parseHeaderInfo(tlrc);
      if (lines != null) info['tlyric'] = lines.join('\n');
    }
    if (rlrc != null && rlrc.isNotEmpty) {
      final lines = parseHeaderInfo(rlrc);
      if (lines != null) info['rlyric'] = lines.join('\n');
    }

    return info;
  }
}

final parseTools = _ParseTools();

({String? lrc, String? tlrc, String? romalrc}) fixTimeLabel(
  String? lrc,
  String? tlrc,
  String? romalrc,
) {
  if (lrc != null && lrc.isNotEmpty) {
    final rxp = RegExp(r'\[(\d{2}:\d{2}):(\d{2})]');
    String fix(String s) =>
        s.replaceAllMapped(rxp, (m) => '[${m.group(1)}.${m.group(2)}]');
    final newLrc = fix(lrc);
    final newTlrc = tlrc == null ? tlrc : fix(tlrc);
    if (newLrc != lrc || newTlrc != tlrc) {
      lrc = newLrc;
      tlrc = newTlrc;
      if (romalrc != null && romalrc.isNotEmpty) {
        romalrc = romalrc
            .replaceAllMapped(
              RegExp(r'\[(\d{2}:\d{2}):(\d{2,3})]'),
              (m) => '[${m.group(1)}.${m.group(2)}]',
            )
            .replaceAllMapped(
              RegExp(r'\[(\d{2}:\d{2}\.\d{2})0]'),
              (m) => '[${m.group(1)}]',
            );
      }
    }
  }

  return (lrc: lrc, tlrc: tlrc, romalrc: romalrc);
}

String? _str(dynamic v) => v?.toString();

CancelableResult<Map<String, dynamic>> getLyric(dynamic songmid) {
  final requestObj = _eapiRequest('/api/song/lyric/v1', {
    'id': songmid,
    'cp': false,
    'tv': 0,
    'lv': 0,
    'rv': 0,
    'kv': 0,
    'yv': 0,
    'ytv': 0,
    'yrv': 0,
  });
  final promise = requestObj.promise.then((resp) {
    final body = resp.body;
    if (body is! Map ||
        body['code'] != 200 ||
        !truthy(pick(body, ['lrc', 'lyric'])))
      throw Exception('Get lyric failed');
    final fixed = fixTimeLabel(
      _str(pick(body, ['lrc', 'lyric'])),
      _str(pick(body, ['tlyric', 'lyric'])),
      _str(pick(body, ['romalrc', 'lyric'])),
    );
    final info = parseTools.parse(
      _str(pick(body, ['yrc', 'lyric'])),
      _str(pick(body, ['ytlrc', 'lyric'])),
      _str(pick(body, ['yromalrc', 'lyric'])),
      fixed.lrc,
      fixed.tlrc,
      fixed.romalrc,
    );
    if (!truthy(info['lyric'])) throw Exception('Get lyric failed');
    return info;
  });
  return CancelableResult(promise, requestObj.cancelHttp);
}
