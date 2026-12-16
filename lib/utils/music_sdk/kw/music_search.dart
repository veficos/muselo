import '../../common.dart' show formatPlayTime;
import '../../index.dart' show decodeName;
import '../../legacy_string.dart' show legacyFormEncode;
import 'response_values.dart';
import '../../request.dart';
import '../base.dart';
import '../../legacy_undefined.dart';
import 'util.dart';

class KwMusicSearch extends MusicSearchApi {
  int limit = 30;
  num total = 0;
  int page = 0;
  num allPage = 1;

  Future<dynamic> musicSearch(String str, int page, int limit) {
    final obj = httpFetch(
      'http://search.kuwo.cn/r.s?client=kt&${legacyFormEncode({'all': str})}&pn=${page - 1}&rn=$limit&uid=794762570&ver=kwplayer_ar_9.2.2.1&vipver=1&show_copyright_off=1&newver=1&ft=music&cluster=0&strategy=2012&encoding=utf8&rformat=json&vermerge=1&mobi=1&issubtitle=1',
    );
    return obj.promise.then((r) => r.body);
  }

  List<Map<String, dynamic>>? handleResult(dynamic rawData) {
    final result = <Map<String, dynamic>>[];
    if (!kwTruthy(rawData)) return result;
    for (var index = 0; index < kwNumber(kwRead(rawData, 'length')); index++) {
      final info = kwRead(rawData, '$index');
      final songId = (kwRead(info, 'MUSICRID') as String).replaceFirst(
        'MUSIC_',
        '',
      );
      if (!kwTruthy(kwRead(info, 'N_MINFO'))) return null;
      final types = <Map<String, dynamic>>[];
      final types0 = <String, dynamic>{};
      for (final i in (kwRead(info, 'N_MINFO') as String).split(';')) {
        final m = kwMInfoRxp.firstMatch(i);
        if (m == null) continue;
        final size = m.group(4)!;
        kwAddQualityType(types, types0, m.group(2), size, size.toUpperCase());
      }
      final interval = kwParseInt(kwRead(info, 'DURATION'));
      result.add({
        'name': decodeName(kwOutput(kwRead(info, 'SONGNAME'))),
        'singer': formatSinger(decodeName(kwOutput(kwRead(info, 'ARTIST')))),
        'source': 'kw',
        'songmid': songId,
        'albumId': decodeName(
          kwTruthy(kwRead(info, 'ALBUMID')) ? kwRead(info, 'ALBUMID') : '',
        ),
        'interval': interval.isNaN ? 0 : formatPlayTime(interval),
        'albumName': decodeName(
          kwTruthy(kwRead(info, 'ALBUM')) ? kwRead(info, 'ALBUM') : '',
        ),
        'lrc': null,
        'img': null,
        'otherSource': null,
        'types': types.reversed.toList(),
        '_types': types0,
        'typeUrl': <String, dynamic>{},
      });
    }
    return result;
  }

  @override
  Future<Map<String, dynamic>> search(
    String str, [
    int page = 1,
    dynamic limit = legacyUndefined,
    int retryNum = 0,
  ]) async {
    if (retryNum > 2) throw Exception('try max num');
    if (legacyNullish(limit)) limit = this.limit;
    final result = await musicSearch(str, page, limit);
    if (!kwTruthy(result) ||
        (kwRead(result, 'TOTAL') != '0' && kwRead(result, 'SHOW') == '0')) {
      return search(str, page, limit, retryNum + 1);
    }
    final list = handleResult(kwRead(result, 'abslist'));
    if (list == null) return search(str, page, limit, retryNum + 1);
    total = kwParseInt(kwRead(result, 'TOTAL'));
    this.page = page;
    allPage = (total / limit).ceilToDouble();
    return {
      'list': list,
      'allPage': allPage,
      'total': total,
      'limit': limit,
      'source': 'kw',
    };
  }
}
