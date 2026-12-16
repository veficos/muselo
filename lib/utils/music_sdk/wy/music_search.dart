import '../../common.dart' show formatPlayTime;
import '../base.dart';
import '../../legacy_undefined.dart';
import 'response_values.dart';
import 'music_detail.dart' show buildWyTypes;
import 'utils/index.dart';

class WyMusicSearch extends MusicSearchApi {
  int limit = 30;
  dynamic total = 0;
  int page = 0;
  num allPage = 1;

  Future<dynamic> musicSearch(String str, int page, int limit) async {
    final searchRequest = eapiRequest('/api/search/song/list/page', {
      'keyword': str,
      'needCorrect': '1',
      'channel': 'typing',
      'offset': limit * (page - 1),
      'scene': 'normal',
      'total': page == 1,
      'limit': limit,
    });
    final resp = await searchRequest.promise;
    return resp.body;
  }

  String getSinger(dynamic singers) => wySinger(singers);

  List<Map<String, dynamic>> handleResult(dynamic rawList) {
    if (!wyTruthy(rawList)) return [];
    return (rawList as List).map((raw) {
      final item = wyRead(wyRead(raw, 'baseInfo'), 'simpleSongData');
      final t = buildWyTypes(wyRead(item, 'privilege'), item);

      return <String, dynamic>{
        'singer': getSinger(wyRead(item, 'ar')),
        'name': wyRead(item, 'name'),
        'albumName': wyRead(wyRead(item, 'al'), 'name'),
        'albumId': wyRead(wyRead(item, 'al'), 'id'),
        'source': 'wy',
        'interval': formatPlayTime(wyNumber(wyRead(item, 'dt')) / 1000),
        'songmid': wyRead(item, 'id'),
        'img': wyRead(wyRead(item, 'al'), 'picUrl'),
        'lrc': null,
        'types': t.types,
        '_types': t.types_,
        'typeUrl': <String, dynamic>{},
      };
    }).toList();
  }

  @override
  Future<Map<String, dynamic>> search(
    String str, [
    int page = 1,
    dynamic limit = legacyUndefined,
    int retryNum = 0,
  ]) async {
    if (++retryNum > 3) throw Exception('try max num');
    if (legacyNullish(limit)) limit = this.limit;
    final result = await musicSearch(str, page, limit);
    if (!wyTruthy(result) || wyRead(result, 'code') != 200) {
      return search(str, page, limit, retryNum);
    }
    final data = wyRead(result, 'data');
    final resources = wyRead(data, 'resources');
    final list = handleResult(wyTruthy(resources) ? resources : []);

    final totalCount = wyRead(data, 'totalCount');
    total = wyTruthy(totalCount) ? totalCount : 0;
    this.page = page;
    allPage = (wyNumber(total) / this.limit).ceilToDouble();

    return {
      'list': list,
      'allPage': allPage,
      'limit': this.limit,
      'total': total,
      'source': 'wy',
    };
  }
}

final musicSearch = WyMusicSearch();
