import '../../request.dart';
import '../../legacy_undefined.dart' show legacyNullish, legacyProperty;
import '../base.dart';
import 'music_info.dart';
import 'utils/index.dart';
import 'utils/mrc.dart';

class _MrcTools {
  final lineTime = RegExp(r'^\s*\[(\d+),\d+\]');
  final wordTime = RegExp(r'\(\d+,\d+\)');
  final wordTimeAll = RegExp(r'(\(\d+,\d+\))');
  final _wordTimeParse = RegExp(r'\((\d+),(\d+)\)');

  Map<String, dynamic> parseLyric(String str) {
    str = str.replaceAll('\r', '');
    final lines = str.split('\n');
    final muselolrcLines = <String>[];
    final lrcLines = <String>[];

    for (final line in lines) {
      if (line.length < 6) continue;
      final result = lineTime.firstMatch(line);
      if (result == null) continue;

      final startTime = int.parse(result.group(1)!);
      num time = startTime;
      final ms = (time % 1000).toInt().toString().padLeft(3, '0');
      time /= 1000;
      final m = (time / 60).truncate().toString().padLeft(2, '0');
      time %= 60;
      final s = time.truncate().toString().padLeft(2, '0');
      final timeStr = '$m:$s.$ms';

      final words = line.replaceFirst(lineTime, '');

      lrcLines.add('[$timeStr]${words.replaceAll(wordTimeAll, '')}');

      final timesMatch = wordTimeAll
          .allMatches(words)
          .map((m) => m.group(0)!)
          .toList();
      if (timesMatch.isEmpty) continue;
      final times = timesMatch.map((time) {
        final result = _wordTimeParse.firstMatch(time)!;
        return '<${int.parse(result.group(1)!) - startTime},${result.group(2)}>';
      }).toList();
      final wordArr = words.split(wordTime);
      final sb = StringBuffer();
      for (var index = 0; index < times.length; index++) {
        sb.write(times[index]);
        sb.write(index < wordArr.length ? wordArr[index] : 'undefined');
      }
      muselolrcLines.add('[$timeStr]$sb');
    }
    return {'lyric': lrcLines.join('\n'), 'muselolyric': muselolrcLines.join('\n')};
  }

  Future<dynamic> getText(String url, [int tryNum = 0]) {
    final requestObj = httpFetch(
      url,
      RequestOptions(
        headers: {
          'Referer': 'https://app.c.nf.migu.cn/',
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 5.1.1; Nexus 6 Build/LYZ28E) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/59.0.3071.115 Mobile Safari/537.36',
          'channel': '0146921',
        },
      ),
    );
    return requestObj.promise.then((resp) {
      if (resp.statusCode == 200) return resp.body;
      if (tryNum > 5 || resp.statusCode == 404) throw Exception('歌词获取失败');
      return getText(url, ++tryNum);
    });
  }

  Future<Map<String, dynamic>> getMrc(String url) {
    return getText(url).then((text) => parseLyric(decrypt(text)!));
  }

  Future<Map<String, dynamic>> getLrc(String url) {
    return getText(
      url,
    ).then((text) => <String, dynamic>{'muselolyric': '', 'lyric': text});
  }

  Future<dynamic> getTrc(dynamic url) {
    if (!jsTruthy(url)) return Future.value('');
    return getText(url.toString());
  }

  Future<dynamic> getMusicInfo_(Map<String, dynamic> songInfo) async {
    return legacyNullish(legacyProperty(songInfo, 'mrcUrl'))
        ? getMusicInfo(legacyProperty(songInfo, 'songmid'))
        : songInfo;
  }

  CancelableResult<Map<String, dynamic>> getLyric(
    Map<String, dynamic> songInfo,
  ) {
    return CancelableResult(
      getMusicInfo_(songInfo).then((info) {
        Future<Map<String, dynamic>>? p;
        if (jsTruthy(legacyProperty(info, 'mrcUrl'))) {
          p = getMrc(legacyProperty(info, 'mrcUrl').toString());
        } else if (jsTruthy(legacyProperty(info, 'lrcUrl'))) {
          p = getLrc(legacyProperty(info, 'lrcUrl').toString());
        }
        if (p == null) throw Exception('获取歌词失败');
        return Future.wait<dynamic>([
          p,
          getTrc(legacyProperty(info, 'trcUrl')),
        ]).then((res) {
          final lrcInfo = res[0] as Map<String, dynamic>;
          lrcInfo['tlyric'] = res[1];
          return lrcInfo;
        });
      }),
      () {},
    );
  }
}

final _mrcTools = _MrcTools();

class MgLyric {
  CancelableResult<Map<String, dynamic>> getLyric(
    Map<String, dynamic> songInfo,
  ) {
    final requestObj = _mrcTools.getLyric(songInfo);
    return requestObj;
  }
}

final lyric = MgLyric();
