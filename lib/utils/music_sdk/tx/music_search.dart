import 'dart:math';

import '../base.dart';
import '../../legacy_undefined.dart';
import '../utils.dart' show formatSingerName;
import 'utils/index.dart';
import 'response_values.dart';

final _random = Random();

class TxMusicSearch extends MusicSearchApi {
  int limit = 50;
  dynamic total = 0;
  int page = 0;
  num allPage = 1;
  final successCode = 0;

  Future<dynamic> musicSearch(
    String str,
    int page,
    int limit, [
    int retryNum = 0,
  ]) async {
    if (retryNum > 5) throw Exception('搜索失败');
    final resp = await signRequest({
      'comm': {
        '_channelid': '0',
        '_os_version': '6.2.9200-2',
        'ct': '19',
        'cv': '2151',
        'guid': '1F70E520B2EAA7D25E11760783C53CA9',
        'patch': '118',
        'psrf_access_token_expiresAt': 0,
        'psrf_qqaccess_token': '',
        'psrf_qqopenid': '',
        'psrf_qqunionid': '',
        'tmeAppID': 'qqmusic',
        'tmeLoginType': 0,
        'uin': '0',
        'wid': '7223299733393904640',
      },
      'music.search.SearchCgiService': {
        'module': 'music.search.SearchCgiService',
        'method': 'DoSearchForQQMusicDesktop',
        'param': {
          'grp': 1,
          'num_per_page': limit,
          'page_num': page,
          'query': str,
          'remoteplace': 'txt.newclient.top',
          'search_type': 0,
          'searchid': getSearchId(),
        },
      },
    });
    final body = resp.body;
    var req = txOptional(body, 'music.search.SearchCgiService');
    if (txNullish(req)) req = txOptional(body, 'req');
    if (!txTruthy(req) ||
        !txEqual(txRead(body, 'code'), successCode) ||
        !txEqual(txRead(req, 'code'), successCode)) {
      return musicSearch(str, page, limit, ++retryNum);
    }
    return txRead(req, 'data');
  }

  /// PC 客户端版 searchid：32 位大写十六进制 GUID + 5 位补零随机数 = 37 字符。
  String getSearchId() {
    var guid = '';
    for (var i = 0; i < 32; i++) {
      guid += _random.nextInt(16).toRadixString(16);
    }
    return guid.toUpperCase() +
        _random.nextInt(100000).toString().padLeft(5, '0');
  }

  List<Map<String, dynamic>> handleResult(dynamic rawList) {
    if (rawList == null || rawList is! List) return [];
    final list = <Map<String, dynamic>>[];
    for (final item in rawList) {
      if (!txTruthy(txOptional(txRead(item, 'file'), 'media_mid'))) continue;

      final types = <Map<String, dynamic>>[];
      final types_ = <String, dynamic>{};
      final file = txRead(item, 'file');
      txAddFileTypes(file, types, types_, loose128: true);
      dynamic albumId = '';
      dynamic albumName = '';
      if (txTruthy(txRead(item, 'album'))) {
        albumName = txRead(txRead(item, 'album'), 'name');
        albumId = txRead(txRead(item, 'album'), 'mid');
      }
      final singers = txRead(item, 'singer');
      list.add({
        'singer': formatSingerName(txOutput(singers), 'name'),
        'name': txRead(item, 'title'),
        'albumName': albumName,
        'albumId': albumId,
        'source': 'tx',
        'interval': txTruthy(txRead(item, 'interval'))
            ? txTime(txRead(item, 'interval'))
            : null,
        'songId': txRead(item, 'id'),
        'albumMid': txNullish(txOptional(txRead(item, 'album'), 'mid'))
            ? ''
            : txRead(txRead(item, 'album'), 'mid'),
        'strMediaMid': txRead(file, 'media_mid'),
        'songmid': txRead(item, 'mid'),
        'img': txCover(singers, albumId, albumId == '' || albumId == '空'),
        'types': types,
        '_types': types_,
        'typeUrl': <String, dynamic>{},
      });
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
    if (legacyNullish(limit)) limit = this.limit;
    final data = await musicSearch(str, page, limit);
    final body = txRead(data, 'body'), meta = txRead(data, 'meta');
    final list = handleResult(txRead(txRead(body, 'song'), 'list'));
    final rawTotal = txRead(meta, 'sum');
    total = rawTotal;
    this.page = page;
    allPage = (txNumber(rawTotal) / limit).ceilToDouble();

    return {
      'list': list,
      'allPage': allPage,
      'limit': limit,
      'total': total,
      'source': 'tx',
    };
  }
}

final musicSearch = TxMusicSearch();
