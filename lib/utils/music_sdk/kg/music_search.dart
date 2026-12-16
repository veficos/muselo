import '../../index.dart' show decodeName;
import '../../legacy_string.dart' show legacyFormEncode;
import 'response_values.dart';
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../request.dart';
import '../base.dart';
import '../../legacy_undefined.dart';
import '../utils.dart' show formatSingerName;

class KgMusicSearch extends MusicSearchApi {
  int limit = 30;
  dynamic total = 0;
  int page = 0;
  num allPage = 1;

  Future<dynamic> musicSearch(String str, int page, int limit) => httpFetch(
    'https://songsearch.kugou.com/song_search_v2?${legacyFormEncode({'keyword': str})}&page=$page&pagesize=$limit&userid=0&clientver=&platform=WebFilter&filter=2&iscorrection=1&privilege_filter=0&area_code=1',
  ).promise.then((r) => r.body);

  Map<String, dynamic> filterData(dynamic rawData) {
    final types = <Map<String, dynamic>>[];
    final types0 = <String, dynamic>{};
    void add(String sizeKey, String hashKey, String type) {
      final s = kgRead(rawData, sizeKey);
      if (s is num && s == 0) return;
      final size = kgSize(s);
      types.add({'type': type, 'size': size, 'hash': kgRead(rawData, hashKey)});
      types0[type] = {'size': size, 'hash': kgRead(rawData, hashKey)};
    }

    add('FileSize', 'FileHash', '128k');
    add('HQFileSize', 'HQFileHash', '320k');
    add('SQFileSize', 'SQFileHash', 'flac');
    add('ResFileSize', 'ResFileHash', 'flac24bit');
    final suffixValue = kgRead(rawData, 'Suffix');
    final suffix = legacyTruthy(kgOutput(suffixValue))
        ? ' ${kgString(suffixValue)}'
        : '';
    final name = kgString(kgRead(rawData, 'OriSongName'));
    return {
      'singer': decodeName(
        formatSingerName(kgOutput(kgRead(rawData, 'Singers')), 'name'),
      ),
      'name': decodeName('$name$suffix'),
      'albumName': decodeName(kgOutput(kgRead(rawData, 'AlbumName'))),
      'albumId': kgRead(rawData, 'AlbumID'),
      'songmid': kgRead(rawData, 'Audioid'),
      'source': 'kg',
      'interval': kgTime(kgRead(rawData, 'Duration')),
      '_interval': kgRead(rawData, 'Duration'),
      'img': null,
      'lrc': null,
      'otherSource': null,
      'hash': kgRead(rawData, 'FileHash'),
      'types': types,
      '_types': types0,
      'typeUrl': <String, dynamic>{},
    };
  }

  List<Map<String, dynamic>> handleResult(dynamic rawData) {
    final ids = <dynamic>{};
    final list = <Map<String, dynamic>>[];
    for (final item in rawData as List) {
      final key = kgSearchKey(
        kgRead(item, 'Audioid'),
        kgRead(item, 'FileHash'),
      );
      if (!ids.add(key)) continue;
      list.add(filterData(item));
      final group = kgRead(item, 'Grp');
      kgCheckGroup(group);
      final Iterable<dynamic> children = group is String
          ? group.runes.map(String.fromCharCode)
          : group as List;
      for (final childItem in children) {
        final key = kgSearchKey(
          kgRead(childItem, 'Audioid'),
          kgRead(childItem, 'FileHash'),
        );
        if (!ids.add(key)) continue;
        list.add(filterData(childItem));
      }
    }
    return list;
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
    if (!legacyTruthy(result) || kgRead(result, 'error_code') != 0) {
      return search(str, page, limit, retryNum);
    }
    final data = kgRead(result, 'data');
    final list = handleResult(kgRead(data, 'lists'));
    final rawTotal = kgRead(data, 'total');
    total = rawTotal;
    this.page = page;
    allPage = (kgNumber(rawTotal) / limit).ceilToDouble();
    return {
      'list': list,
      'allPage': allPage,
      'limit': limit,
      'total': total,
      'source': 'kg',
    };
  }
}
