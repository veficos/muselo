import '../../index.dart' show formatPlayCount;
import '../../request.dart';
import '../../legacy_undefined.dart';
import '../../legacy_string.dart'
    show legacyString, legacyJsonEqual, legacyEncodeURIComponent;
import '../../../config/legacy_values.dart' show legacyParseInt;
import '../base.dart';
import 'music_info.dart';
import 'music_search.dart' show createSignature;
import 'utils/index.dart';

dynamic _read(dynamic value, Object key) => legacyProperty(value, '$key');
List<dynamic> _list(dynamic value) {
  if (value is! List) throw ArgumentError('Expected an array');
  return value;
}

Iterable<dynamic> _iterable(dynamic value) {
  if (value is List) return value;
  if (value is String) return value.runes.map(String.fromCharCode);
  throw ArgumentError('Value is not iterable');
}

class MgSongList extends SongListApi {
  RequestObj? _requestObjTags;
  RequestObj? _requestObjList;
  int limitList = 30;
  int limitSong = 30;
  final successCode = '000000';
  final Map<String, Map<String, dynamic>> cachedDetailInfo = {};
  final Map<String, String> cachedUrl = {};

  @override
  final List<Map<String, dynamic>> sortList = const [
    {'name': '推荐', 'id': '15127315', 'tid': 'recommend'},
  ];

  final regExpsListDetailLink = RegExp(
    r'^.+\/playlist\/(\d+)(?:\?.*|&.*$|#.*$|$)',
  );

  final tagsUrl =
      'https://app.c.nf.migu.cn/pc/v1.0/template/musiclistplaza-taglist/release';

  String getSongListUrl(String sortId, String tagId, int page) {
    if (tagId.isEmpty) {
      return 'https://app.c.nf.migu.cn/pc/bmw/page-data/playlist-square-recommend/v1.0?templateVersion=2&pageNo=$page';
    }
    return 'https://app.c.nf.migu.cn/pc/v1.0/template/musiclistplaza-listbytag/release?pageNumber=$page&templateVersion=2&tagId=$tagId';
  }

  String getSongListDetailUrl(String id, int page) {
    return 'https://app.c.nf.migu.cn/MIGUM3.0/resource/playlist/song/v2.0?pageNo=$page&pageSize=$limitSong&playlistId=$id';
  }

  final Map<String, String> defaultHeaders = const {
    'User-Agent':
        'Mozilla/5.0 (iPhone; CPU iPhone OS 13_2_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/13.0.3 Mobile/15E148 Safari/604.1',
    'Referer': 'https://m.music.migu.cn/',
  };

  Future<Map<String, dynamic>> getListDetailList(
    String id,
    int page, [
    int tryNum = 0,
  ]) {
    if (tryNum > 2) return Future.error(Exception('try max num'));
    final requestObjListDetail = httpFetch(
      getSongListDetailUrl(id, page),
      RequestOptions(headers: {...defaultHeaders}),
    );
    return requestObjListDetail.promise.then((resp) {
      final body = resp.body;
      if (legacyProperty(body, 'code') != successCode) {
        return getListDetailList(id, page, ++tryNum);
      }
      return <String, dynamic>{
        'list': filterMusicInfoListV5(
          legacyProperty(legacyProperty(body, 'data'), 'songList'),
        ),
        'page': page,
        'limit': limitSong,
        'total': legacyProperty(legacyProperty(body, 'data'), 'totalCount'),
        'source': 'mg',
      };
    });
  }

  Future<Map<String, dynamic>> getListDetailInfo(String id, [int tryNum = 0]) {
    if (tryNum > 2) return Future.error(Exception('try max num'));

    if (cachedDetailInfo[id] != null) return Future.value(cachedDetailInfo[id]);
    final requestObjListDetailInfo = httpFetch(
      'https://c.musicapp.migu.cn/MIGUM3.0/resource/playlist/v2.0?playlistId=$id',
      RequestOptions(headers: {...defaultHeaders}),
    );
    return requestObjListDetailInfo.promise.then((resp) {
      final body = resp.body;
      if (_read(body, 'code') != successCode) {
        return getListDetail(id, ++tryNum);
      }
      final data = _read(body, 'data');
      final info = cachedDetailInfo[id] = <String, dynamic>{
        'name': _read(data, 'title'),
        'img': _read(_read(data, 'imgItem'), 'img'),
        'desc': _read(data, 'summary'),
        'author': _read(data, 'ownerName'),
        'play_count': formatPlayCount(
          _read(_read(data, 'opNumItem'), 'playNum'),
        ),
      };
      return info;
    });
  }

  Future<Map<String, dynamic>> getDetailUrl(
    String link,
    int page, [
    int retryNum = 0,
  ]) async {
    if (retryNum > 3) throw Exception('link try max num');

    final requestObjListDetailLink = httpFetch(
      link,
      RequestOptions(
        headers: {
          'User-Agent':
              'Mozilla/5.0 (iPhone; CPU iPhone OS 9_1 like Mac OS X) AppleWebKit/601.1.46 (KHTML, like Gecko) Version/9.0 Mobile/13B143 Safari/601.1',
          'Referer': link,
        },
      ),
    );
    final resp = await requestObjListDetailLink.promise;
    final location = resp.url;
    if (resp.statusCode > 400) return getDetailUrl(link, page, ++retryNum);
    if (location.split('?')[0] != link.split('?')[0]) {
      cachedUrl[link] = location;
      return getListDetail(location, page);
    }
    throw Exception('link get failed');
  }

  /// 获取歌曲列表内的音乐
  @override
  Future<Map<String, dynamic>> getListDetail(
    String id,
    int page, [
    int retryNum = 0,
  ]) {
    if (RegExp(r'\/playlist[/?]').hasMatch(id)) {
      final m = RegExp(r'(?:playlistId|id)=(\d+)').firstMatch(id)?.group(1);
      if (m == null || m.isEmpty) {
        return Future.error(Exception('list detail id parse failed'));
      }
      id = m;
    } else if (regExpsListDetailLink.hasMatch(id)) {
      id = id.replaceFirstMapped(regExpsListDetailLink, (m) => m.group(1)!);
    } else if (RegExp(r'[?&:/]').hasMatch(id)) {
      final url = cachedUrl[id];
      return url != null ? getListDetail(url, page) : getDetailUrl(id, page);
    }

    return Future.wait([
      getListDetailList(id, page, retryNum),
      getListDetailInfo(id, retryNum),
    ], eagerError: true).then((res) {
      final listData = res[0];
      listData['info'] = res[1];
      return listData;
    });
  }

  /// 获取列表数据
  @override
  Future<Map<String, dynamic>> getList(
    String sortId,
    String tagId,
    int page, [
    int tryNum = 0,
  ]) {
    _requestObjList?.cancelHttp();
    if (tryNum > 2) return Future.error(Exception('try max num'));
    final requestObj = _requestObjList = httpFetch(
      getSongListUrl(sortId, tagId, page),
      RequestOptions(headers: {...defaultHeaders}),
    );
    return requestObj.promise.then((resp) {
      final body = resp.body;
      if (_read(body, 'code') != '000000') {
        return getList(sortId, tagId, page, ++tryNum);
      }
      final data = _read(body, 'data');
      final list = jsTruthy(_read(data, 'contents'))
          ? filterList2(_read(data, 'contents'))
          : filterList(
              _read(_read(_read(data, 'contentItemList'), 1), 'itemList'),
            );
      return <String, dynamic>{
        'list': list,
        'total': 99999,
        'page': page,
        'limit': limitList,
        'source': 'mg',
      };
    });
  }

  List<Map<String, dynamic>> filterList2(
    dynamic listData, [
    List<Map<String, dynamic>>? list,
    Set<dynamic>? ids,
  ]) {
    list ??= [];
    ids ??= <dynamic>{};
    for (final item in _iterable(listData)) {
      if (jsTruthy(_read(item, 'contents'))) {
        filterList2(_read(item, 'contents'), list, ids);
      } else if (legacyJsonEqual(_read(item, 'resType'), '2021') &&
          !ids.contains(_read(item, 'resId'))) {
        ids.add(_read(item, 'resId'));
        list.add({
          'id': legacyString(_read(item, 'resId')),
          'author': '',
          'name': _read(item, 'txt'),
          'img': _read(item, 'img'),
          'desc': _read(item, 'txt2'),
          'source': 'mg',
        });
      }
    }
    return list;
  }

  List<Map<String, dynamic>> filterList(dynamic rawData) {
    return _list(rawData).map((item) {
      final barList = _read(item, 'barList');
      return <String, dynamic>{
        'play_count': legacyNullish(_read(barList, 0))
            ? legacyUndefined
            : _read(_read(barList, 0), 'title'),
        'id': legacyString(_read(_read(item, 'logEvent'), 'contentId')),
        'author': '',
        'name': _read(item, 'title'),
        'img': _read(item, 'imageUrl'),
        'desc': '',
        'source': 'mg',
      };
    }).toList();
  }

  /// 获取标签
  Future<Map<String, dynamic>> getTag([int tryNum = 0]) {
    _requestObjTags?.cancelHttp();
    if (tryNum > 2) return Future.error(Exception('try max num'));
    final requestObj = _requestObjTags = httpFetch(
      tagsUrl,
      RequestOptions(headers: {...defaultHeaders}),
    );
    return requestObj.promise.then((resp) {
      final body = resp.body;
      if (_read(body, 'code') != successCode) return getTag(++tryNum);
      return filterTagInfo(_read(body, 'data'));
    });
  }

  Map<String, dynamic> _tagItem(dynamic c) {
    final raw = _read(c, 'texts');
    final List<dynamic> texts;
    if (raw is List) {
      texts = raw;
    } else if (raw is String) {
      texts = raw.runes.map(String.fromCharCode).toList();
    } else {
      throw ArgumentError('texts is not iterable');
    }
    return {'id': _read(texts, 1), 'name': _read(texts, 0), 'source': 'mg'};
  }

  Map<String, dynamic> filterTagInfo(dynamic rawList) {
    final raw = _list(rawList);
    return {
      'hotTag': _list(_read(_read(raw, 0), 'content')).map(_tagItem).toList(),
      'tags': raw
          .skip(1)
          .map(
            (item) => <String, dynamic>{
              'name': _read(_read(item, 'header'), 'title'),
              'list': _list(_read(item, 'content')).map(_tagItem).toList(),
            },
          )
          .toList(),
      'source': 'mg',
    };
  }

  @override
  Future<Map<String, dynamic>> getTags([int tryNum = 0]) {
    return getTag();
  }

  List<Map<String, dynamic>> filterSongListResult(dynamic raw) {
    final list = <Map<String, dynamic>>[];
    for (final item in _list(raw)) {
      if (!jsTruthy(_read(item, 'id'))) continue;

      final playCount = legacyParseInt(legacyString(_read(item, 'playNum')));
      list.add({
        'play_count': playCount.isNaN ? 0 : formatPlayCount(playCount),
        'id': _read(item, 'id'),
        'author': _read(item, 'userName'),
        'name': _read(item, 'name'),
        'img': _read(item, 'musicListPicUrl'),
        'total': _read(item, 'musicNum'),
        'source': 'mg',
      });
    }
    return list;
  }

  @override
  Future<Map<String, dynamic>> search(
    String text,
    int page, [
    dynamic limit = 20,
    int retryNum = 0,
  ]) {
    if (limit is LegacyUndefined) limit = 20;
    final timeStr = DateTime.now().millisecondsSinceEpoch.toString();
    final signResult = createSignature(timeStr, text);
    return createHttpFetch(
      'https://jadeite.migu.cn/music_search/v3/search/searchAll?isCorrect=1&isCopyright=1&searchSwitch=%7B%22song%22%3A0%2C%22album%22%3A0%2C%22singer%22%3A0%2C%22tagSong%22%3A0%2C%22mvSong%22%3A0%2C%22bestShow%22%3A0%2C%22songlist%22%3A1%2C%22lyricSong%22%3A0%7D&pageSize=$limit&text=${legacyEncodeURIComponent(text)}&pageNo=$page&sort=0&sid=USS',
      RequestOptions(
        headers: {
          'uiVersion': 'A_music_3.6.1',
          'deviceId': signResult.deviceId,
          'timestamp': timeStr,
          'sign': signResult.sign,
          'channel': '0146921',
          'User-Agent':
              'Mozilla/5.0 (Linux; U; Android 11.0.0; zh-cn; MI 11 Build/OPR1.170623.032) AppleWebKit/534.30 (KHTML, like Gecko) Version/4.0 Mobile Safari/534.30',
        },
      ),
    ).then((body) {
      if (!jsTruthy(_read(body, 'songListResultData'))) {
        throw Exception('get song list faild.');
      }

      final list = filterSongListResult(
        _read(_read(body, 'songListResultData'), 'result'),
      );
      return <String, dynamic>{
        'list': list,
        'limit': limit,
        'total': legacyParseInt(
          legacyString(_read(_read(body, 'songListResultData'), 'totalCount')),
        ),
        'source': 'mg',
      };
    });
  }
}

final songList = MgSongList();
