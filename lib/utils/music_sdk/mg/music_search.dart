import '../../request.dart';
import '../../legacy_undefined.dart';
import '../../legacy_string.dart' show legacyString, legacyEncodeURIComponent;
import '../../../config/legacy_values.dart' show legacyParseInt;
import '../../common.dart' show sizeFormate, formatPlayTime;
import '../base.dart';
import '../utils.dart' show toMD5, formatSingerName;
import 'utils/index.dart';

({String sign, String deviceId}) createSignature(String time, String str) {
  const deviceId = '963B7AA0D21511ED807EE5846EC87D20';
  const signatureMd5 = '6cdc72a439cef99a3418d2a78aa28c73';
  final sign = toMD5(
    '$str${signatureMd5}yyapp2d16148780a1dcc7408e06336b98cfd50$deviceId$time',
  );
  return (sign: sign, deviceId: deviceId);
}

String _formatSize(dynamic type) {
  final size = legacyProperty(type, 'asize');
  return sizeFormate(
    legacyNullish(size) ? legacyProperty(type, 'isize') : size,
  );
}

final _httpRxp = RegExp(r'https?:');

class MgMusicSearch extends MusicSearchApi {
  int limit = 20;
  num total = 0;
  int page = 0;
  num allPage = 1;

  Future<dynamic> musicSearch(String str, int page, int limit) {
    final time = DateTime.now().millisecondsSinceEpoch.toString();
    final signData = createSignature(time, str);
    final searchRequest = httpFetch(
      'https://jadeite.migu.cn/music_search/v3/search/searchAll?isCorrect=0&isCopyright=1&searchSwitch=%7B%22song%22%3A1%2C%22album%22%3A0%2C%22singer%22%3A0%2C%22tagSong%22%3A1%2C%22mvSong%22%3A0%2C%22bestShow%22%3A1%2C%22songlist%22%3A0%2C%22lyricSong%22%3A0%7D&pageSize=$limit&text=${legacyEncodeURIComponent(str)}&pageNo=$page&sort=0&sid=USS',
      RequestOptions(
        headers: {
          'uiVersion': 'A_music_3.6.1',
          'deviceId': signData.deviceId,
          'timestamp': time,
          'sign': signData.sign,
          'channel': '0146921',
          'User-Agent':
              'Mozilla/5.0 (Linux; U; Android 11.0.0; zh-cn; MI 11 Build/OPR1.170623.032) AppleWebKit/534.30 (KHTML, like Gecko) Version/4.0 Mobile Safari/534.30',
        },
      ),
    );
    return searchRequest.promise.then((resp) => resp.body);
  }

  List<Map<String, dynamic>> filterData(dynamic rawData) {
    final list = <Map<String, dynamic>>[];
    final ids = <dynamic>{};

    if (rawData is! List) {
      throw ArgumentError('rawData.forEach is not a function');
    }
    for (final item in rawData) {
      if (item is! List) {
        throw ArgumentError('item.forEach is not a function');
      }
      for (final data in item) {
        final songId = legacyProperty(data, 'songId');
        final copyrightId = legacyProperty(data, 'copyrightId');
        if (!jsTruthy(songId) ||
            !jsTruthy(copyrightId) ||
            ids.contains(copyrightId)) {
          continue;
        }
        ids.add(copyrightId);

        final types = <Map<String, dynamic>>[];
        final typesMap = <String, dynamic>{};
        final formats = legacyProperty(data, 'audioFormats');
        if (jsTruthy(formats)) {
          if (formats is! List) {
            throw ArgumentError('audioFormats.forEach is not a function');
          }
          for (final type in formats) {
            String size;
            switch (legacyProperty(type, 'formatType')) {
              case 'PQ':
                size = _formatSize(type);
                types.add({'type': '128k', 'size': size});
                typesMap['128k'] = {'size': size};
                break;
              case 'HQ':
                size = _formatSize(type);
                types.add({'type': '320k', 'size': size});
                typesMap['320k'] = {'size': size};
                break;
              case 'SQ':
                size = _formatSize(type);
                types.add({'type': 'flac', 'size': size});
                typesMap['flac'] = {'size': size};
                break;
              case 'ZQ24':
                size = _formatSize(type);
                types.add({'type': 'flac24bit', 'size': size});
                typesMap['flac24bit'] = {'size': size};
                break;
            }
          }
        }

        dynamic img = jsOr(
          jsOr(
            jsOr(legacyProperty(data, 'img3'), legacyProperty(data, 'img2')),
            legacyProperty(data, 'img1'),
          ),
          null,
        );
        if (jsTruthy(img) &&
            !_httpRxp.hasMatch(legacyString(legacyProperty(data, 'img3')))) {
          img = 'http://d.musicapp.migu.cn${legacyString(img)}';
        }

        list.add({
          'singer': formatSingerName(
            legacyNullish(legacyProperty(data, 'singerList'))
                ? null
                : legacyProperty(data, 'singerList'),
          ),
          'name': legacyProperty(data, 'name'),
          'albumName': legacyProperty(data, 'album'),
          'albumId': legacyProperty(data, 'albumId'),
          'songmid': songId,
          'copyrightId': copyrightId,
          'source': 'mg',
          'interval': formatPlayTime(legacyProperty(data, 'duration')),
          'img': img,
          'lrc': null,
          'lrcUrl': legacyProperty(data, 'lrcUrl'),
          'mrcUrl': legacyProperty(data, 'mrcurl'),
          'trcUrl': legacyProperty(data, 'trcUrl'),
          'types': types,
          '_types': typesMap,
          'typeUrl': <String, dynamic>{},
        });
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
  ]) {
    if (++retryNum > 3) return Future.error(Exception('try max num'));
    final lim = legacyNullish(limit) ? this.limit : limit;
    return musicSearch(str, page, lim).then((result) {
      if (!jsTruthy(result) || legacyProperty(result, 'code') != '000000') {
        throw Exception(
          jsTruthy(result) ? jsString(legacyProperty(result, 'info')) : '搜索失败',
        );
      }
      final songResultData = jsOr(legacyProperty(result, 'songResultData'), {
        'resultList': [],
        'totalCount': 0,
      });

      final list = filterData(legacyProperty(songResultData, 'resultList'));

      total = legacyParseInt(
        legacyString(legacyProperty(songResultData, 'totalCount')),
      );
      this.page = page;
      allPage = (total / lim).ceilToDouble();

      return <String, dynamic>{
        'list': list,
        'allPage': allPage,
        'limit': lim,
        'total': total,
        'source': 'mg',
      };
    });
  }
}

final musicSearch = MgMusicSearch();
