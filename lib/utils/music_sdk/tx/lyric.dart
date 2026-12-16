import 'dart:async';
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../legacy_undefined.dart' show legacyProperty, LegacyUndefined;
import '../../common.dart' show jsParseInt;
import '../../request.dart';
import '../base.dart';
import 'music_info.dart';
import 'qrc_decode.dart';
import 'utils/js_compat.dart';

final Map<dynamic, dynamic> _songIdMap = {};
final Map<dynamic, Future<Map<String, dynamic>?>> _promises = {};

Future<Map<String, String>> decodeLyric(
  String? lrc,
  String? tlrc,
  String? rlrc,
) async => {
  'lyric': await decodeQrc(lrc),
  'tlyric': await decodeQrc(tlrc),
  'rlyric': await decodeQrc(rlrc),
};

/// JS parseInt：无法解析时返回 NaN
double _parseIntNaN(dynamic v) => jsParseInt(v)?.toDouble() ?? double.nan;

class _ParseTools {
  final rxpLineTime = RegExp(r'^\[(\d+),\d+\]');
  final rxpLineTime2 = RegExp(r'^\[([\d:.]+)\]');
  final rxpWordTime = RegExp(r'\(\d+,\d+\)');
  final rxpWordTimeAll = RegExp(r'(\(\d+,\d+\))');
  final _wordTimeItem = RegExp(r'\((\d+),(\d+)\)');

  String msFormat(num timeMs) {
    if (timeMs.isNaN) return '';
    final ms = (timeMs % 1000).toInt();
    final t = timeMs / 1000;
    final m = (t / 60).truncate().toString().padLeft(2, '0');
    final s = (t % 60).truncate().toString().padLeft(2, '0');
    return '[$m:$s.${ms.toString().padLeft(3, '0')}]';
  }

  Map<String, String> parseLyric(String lrc) {
    lrc = lrc.trim();
    lrc = lrc.replaceAll('\r', '');
    if (lrc.isEmpty) return {'lyric': '', 'muselolyric': ''};
    final lines = lrc.split('\n');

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
        if (rxpLineTime2.hasMatch(line)) {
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
      final sb = StringBuffer();
      for (var index = 0; index < times.length; index++) {
        sb.write(times[index]);
        sb.write(index < wordArr.length ? wordArr[index] : 'undefined');
      }
      muselolrcLines.add('$startTimeStr$sb');
    }
    return {'lyric': lrcLines.join('\n'), 'muselolyric': muselolrcLines.join('\n')};
  }

  String parseRlyric(String lrc) {
    lrc = lrc.trim();
    lrc = lrc.replaceAll('\r', '');
    if (lrc.isEmpty) return '';
    final lines = lrc.split('\n');

    final lrcLines = <String>[];

    for (var line in lines) {
      line = line.trim();
      final result = rxpLineTime.firstMatch(line);
      if (result == null) continue;

      final startMsTime = int.parse(result.group(1)!);
      final startTimeStr = msFormat(startMsTime);
      if (startTimeStr.isEmpty) continue;

      final words = line.replaceFirst(rxpLineTime, '');

      lrcLines.add('$startTimeStr${words.replaceAll(rxpWordTimeAll, '')}');
    }
    return lrcLines.join('\n');
  }

  String removeTag(String str) {
    return str
        .replaceFirst(RegExp(r'^[\S\s]*?LyricContent="'), '')
        .replaceFirst(RegExp(r'"/>[\S\s]*?$'), '');
  }

  double getIntv(String? interval) {
    if (interval == null || interval.isEmpty) return 0;
    if (!interval.contains('.')) interval += '.0';
    final arr = interval.split(RegExp(r':|\.'));
    while (arr.length < 3) {
      arr.insert(0, '0');
    }
    final m = arr[0], s = arr[1], ms = arr[2];
    return _parseIntNaN(m) * 3600000 +
        _parseIntNaN(s) * 1000 +
        _parseIntNaN(ms);
  }

  String fixRlrcTimeTag(String rlrc, String lrc) {
    final rlrcLines = rlrc.split('\n');
    final lrcLines = lrc.split('\n');
    final newLrc = <String>[];
    for (final line in rlrcLines) {
      final result = rxpLineTime2.firstMatch(line);
      if (result == null) continue;
      final words = line.replaceFirst(rxpLineTime2, '');
      if (words.trim().isEmpty) continue;
      final t1 = getIntv(result.group(1));

      while (lrcLines.isNotEmpty) {
        final lrcLine = lrcLines.removeAt(0);
        final lrcLineResult = rxpLineTime2.firstMatch(lrcLine);
        if (lrcLineResult == null) continue;
        final t2 = getIntv(lrcLineResult.group(1));
        if ((t1 - t2).abs() < 100) {
          newLrc.add(line.replaceFirst(rxpLineTime2, lrcLineResult.group(0)!));
          break;
        }
      }
    }
    return newLrc.join('\n');
  }

  String fixTlrcTimeTag(String tlrc, String lrc) {
    final tlrcLines = tlrc.split('\n');
    final lrcLines = lrc.split('\n');
    final newLrc = <String>[];
    for (final line in tlrcLines) {
      final result = rxpLineTime2.firstMatch(line);
      if (result == null) continue;
      final words = line.replaceFirst(rxpLineTime2, '');
      if (words.trim().isEmpty) continue;
      var time = result.group(1)!;
      if (time.contains('.')) {
        final n = 3 - time.split('.')[1].length;
        if (n > 0) time += ''.padLeft(n, '0');
      }
      final t1 = getIntv(time);

      while (lrcLines.isNotEmpty) {
        final lrcLine = lrcLines.removeAt(0);
        final lrcLineResult = rxpLineTime2.firstMatch(lrcLine);
        if (lrcLineResult == null) continue;
        final t2 = getIntv(lrcLineResult.group(1));
        if ((t1 - t2).abs() < 100) {
          newLrc.add(line.replaceFirst(rxpLineTime2, lrcLineResult.group(0)!));
          break;
        }
      }
    }
    return newLrc.join('\n');
  }

  Map<String, dynamic> parse(String? lrc, String? tlrc, String? rlrc) {
    final info = <String, dynamic>{
      'lyric': '',
      'tlyric': '',
      'rlyric': '',
      'muselolyric': '',
    };
    if (lrc != null && lrc.isNotEmpty) {
      final r = parseLyric(removeTag(lrc));
      info['lyric'] = r['lyric'];
      info['muselolyric'] = r['muselolyric'];
    }
    if (rlrc != null && rlrc.isNotEmpty)
      info['rlyric'] = fixRlrcTimeTag(
        parseRlyric(removeTag(rlrc)),
        info['lyric'] as String,
      );
    if (tlrc != null && tlrc.isNotEmpty)
      info['tlyric'] = fixTlrcTimeTag(tlrc, info['lyric'] as String);

    return info;
  }
}

final parseTools = _ParseTools();

class TxLyric {
  final successCode = 0;

  Future<dynamic> getSongId(dynamic mInfo) async {
    final songId = legacyProperty(mInfo, 'songId');
    final songmid = legacyProperty(mInfo, 'songmid');
    if (legacyTruthy(songId)) return songId;
    if (_songIdMap.containsKey(songmid)) return _songIdMap[songmid];
    if (_promises.containsKey(songmid))
      return (await _promises[songmid]!)?['songId'];
    final promise = songmid is LegacyUndefined
        ? getMusicInfo()
        : getMusicInfo(songmid);
    _promises[songmid] = promise;
    try {
      final info = await promise;
      _songIdMap[songmid] = info?['songId'];
      return info?['songId'];
    } finally {
      _promises.remove(songmid);
    }
  }

  Future<Map<String, dynamic>> parseLyric(
    String? lrc,
    String? tlrc,
    String? rlrc,
  ) async {
    final r = await decodeLyric(lrc, tlrc, rlrc);
    return parseTools.parse(r['lyric'], r['tlyric'], r['rlyric']);
  }

  Future<Map<String, dynamic>> _getLyric(dynamic mInfo, int retryNum) async {
    if (retryNum > 3) throw Exception('Get lyric failed');
    final songId = await getSongId(mInfo);
    final requestObj = httpFetch(
      'https://u.y.qq.com/cgi-bin/musicu.fcg',
      RequestOptions(
        method: 'post',
        headers: {
          'referer': 'https://y.qq.com',
          'user-agent':
              'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/86.0.4240.198 Safari/537.36',
        },
        body: {
          'comm': {'ct': '19', 'cv': '1859', 'uin': '0'},
          'req': {
            'method': 'GetPlayLyricInfo',
            'module': 'music.musichallSong.PlayLyricInfo',
            'param': {
              'format': 'json',
              'crypt': 1,
              'ct': 19,
              'cv': 1873,
              'interval': 0,
              'lrc_t': 0,
              'qrc': 1,
              'qrc_t': 0,
              'roma': 1,
              'roma_t': 0,
              'songID': songId,
              'trans': 1,
              'trans_t': 0,
              'type': -1,
            },
          },
        },
      ),
    );
    final resp = await requestObj.promise;
    final body = resp.body;
    if (!looseEq(pick(body, ['code']), successCode) ||
        !looseEq(pick(body, ['req', 'code']), successCode)) {
      if (++retryNum > 3) return _getLyric(songId, retryNum);
      final nested = CancelableResult(_getLyric(songId, retryNum));
      unawaited(
        nested.promise.then<void>(
          (_) {},
          onError: (Object _, StackTrace _) {},
        ),
      );
      return {'cancelHttp': nested.cancelHttp, 'promise': nested.promise};
    }
    final data = body['req']['data'];
    return parseLyric(
      data['lyric']?.toString(),
      data['trans']?.toString(),
      data['roma']?.toString(),
    );
  }

  CancelableResult<Map<String, dynamic>> getLyric(
    Map<String, dynamic> mInfo, [
    int retryNum = 0,
  ]) {
    return CancelableResult(_getLyric(mInfo, retryNum));
  }
}

final lyric = TxLyric();
