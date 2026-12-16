import '../../common.dart' show dateFormat;
import '../../../config/legacy_values.dart' show legacyParseInt;
import '../../index.dart' show formatPlayCount;
import '../../request.dart';
import '../base.dart';
import '../../legacy_undefined.dart';
import 'music_detail.dart';
import 'response_values.dart';
import 'utils/crypto.dart';
import 'utils/index.dart';

String _formatPlayCount(dynamic n) => formatPlayCount(n);

String _objectTag() => '[object Object]';

List<dynamic> _slice(dynamic value, int start, int end) {
  if (value is! List) throw ArgumentError('Expected an array');
  int position(int index) =>
      (index < 0 ? value.length + index : index).clamp(0, value.length);
  final first = position(start), last = position(end);
  return value.sublist(first, last < first ? first : last);
}

List<String> _keys(dynamic value) {
  if (wyNullish(value)) throw ArgumentError('Cannot enumerate null');
  if (value is List || value is String) {
    return [for (var i = 0; i < value.length; i++) '$i'];
  }
  if (value is! Map) return [];
  final indexed = <String>[], named = <String>[];
  for (final key in value.keys.cast<String>()) {
    final number = int.tryParse(key);
    if (number != null &&
        number >= 0 &&
        number < 4294967295 &&
        '$number' == key) {
      indexed.add(key);
    } else {
      named.add(key);
    }
  }
  indexed.sort((a, b) => int.parse(a).compareTo(int.parse(b)));
  return [...indexed, ...named];
}

class WySongList extends SongListApi {
  RequestObj? _requestObjTags;
  RequestObj? _requestObjHotTags;
  RequestObj? _requestObjList;
  final limitList = 30;
  final limitSong = 100000;
  final successCode = 200;
  String cookie = 'MUSIC_U=';

  @override
  final List<Map<String, dynamic>> sortList = const [
    {'name': '最热', 'tid': 'hot', 'id': 'hot'},
  ];

  final regExpListDetailLink = RegExp(r'^.+(?:\?|&)id=(\d+)(?:&.*$|#.*$|$)');
  final regExpListDetailLink2 = RegExp(r'^.+\/playlist\/(\d+)\/\d+\/.+$');

  String _replaceId(String s, RegExp rxp) =>
      s.replaceFirstMapped(rxp, (m) => m.group(1)!);

  Future<String> handleParseId(String link, [int retryNum = 0]) async {
    if (retryNum > 2) throw Exception('link try max num');

    final requestObjListDetailLink = httpFetch(link);
    final resp = await requestObjListDetailLink.promise;
    if (resp.statusCode > 400) return handleParseId(link, ++retryNum);
    final url = resp.url;
    return regExpListDetailLink.hasMatch(url)
        ? _replaceId(url, regExpListDetailLink)
        : _replaceId(url, regExpListDetailLink2);
  }

  Future<({String id, String? cookie})> getListId(String id) async {
    String? cookie;
    if (id.contains('###')) {
      final parts = id.split('###');
      id = parts[0];
      cookie = 'MUSIC_U=${parts.length > 1 ? parts[1] : 'undefined'}';
    }
    if (RegExp(r'[?&:/]').hasMatch(id)) {
      if (regExpListDetailLink.hasMatch(id)) {
        id = _replaceId(id, regExpListDetailLink);
      } else if (regExpListDetailLink2.hasMatch(id)) {
        id = _replaceId(id, regExpListDetailLink2);
      } else {
        id = await handleParseId(id);
      }
    }
    return (id: id, cookie: cookie);
  }

  @override
  Future<Map<String, dynamic>> getListDetail(
    String id,
    int page, [
    int tryNum = 0,
  ]) async {
    if (tryNum > 2) throw Exception('try max num');

    final r = await getListId(id);
    final listId = r.id;
    if (r.cookie != null) cookie = r.cookie!;

    final requestObjListDetail = eapiRequest('/api/v3/playlist/detail', {
      'id': listId,
      'n': limitSong,
      's': 8,
    }, cookie);
    final resp = await requestObjListDetail.promise;
    final body = resp.body;
    if (resp.statusCode != 200 || wyRead(body, 'code') != successCode) {
      return getListDetail(listId, page, ++tryNum);
    }
    const limit = 1000;
    final rangeStart = (page - 1) * limit;
    final playlist = wyRead(body, 'playlist');
    final trackIds = wyRead(playlist, 'trackIds');
    List<dynamic> list;
    if (wyEqual(
      wyRead(trackIds, 'length'),
      wyRead(wyRead(body, 'privileges'), 'length'),
    )) {
      list = filterListDetail(body);
    } else {
      try {
        final end = limit * page;
        final sliced = _slice(trackIds, rangeStart, end);
        list =
            (await musicDetailApi.getList(
                  sliced.map((trackId) => wyRead(trackId, 'id')).toList(),
                ))['list']
                as List;
      } catch (err) {
        if (err.toString().replaceFirst('Exception: ', '') == 'try max num') {
          rethrow;
        } else {
          return getListDetail(listId, page, ++tryNum);
        }
      }
    }
    return {
      'list': list,
      'page': page,
      'limit': limit,
      'total': wyRead(trackIds, 'length'),
      'source': 'wy',
      'info': {
        'play_count': _formatPlayCount(wyRead(playlist, 'playCount')),
        'name': wyRead(playlist, 'name'),
        'img': wyRead(playlist, 'coverImgUrl'),
        'desc': wyRead(playlist, 'description'),
        'author': wyRead(wyRead(playlist, 'creator'), 'nickname'),
      },
    };
  }

  List<Map<String, dynamic>> filterListDetail(dynamic body) => filterWySongs(
    wyRead(wyRead(body, 'playlist'), 'tracks'),
    wyRead(body, 'privileges'),
    playlist: true,
  );

  @override
  Future<Map<String, dynamic>> getList(
    String sortId,
    String tagId,
    int page, [
    int tryNum = 0,
  ]) async {
    if (tryNum > 2) throw Exception('try max num');
    _requestObjList?.cancelHttp();
    final obj = _requestObjList = httpFetch(
      'https://music.163.com/weapi/playlist/list',
      RequestOptions(
        method: 'post',
        form: weapi({
          'cat': tagId.isNotEmpty ? tagId : '全部',
          'order': sortId,
          'limit': limitList,
          'offset': limitList * (page - 1),
          'total': true,
        }),
      ),
    );
    final resp = await obj.promise;
    final body = resp.body;
    if (wyRead(body, 'code') != successCode) {
      return getList(sortId, tagId, page, ++tryNum);
    }
    return {
      'list': filterList(wyRead(body, 'playlists')),
      'total': legacyParseInt(wyString(wyRead(body, 'total'))),
      'page': page,
      'limit': limitList,
      'source': 'wy',
    };
  }

  List<Map<String, dynamic>> filterList(dynamic rawData) {
    if (rawData is! List) throw ArgumentError('Expected an array');
    return rawData
        .map(
          (item) => <String, dynamic>{
            'play_count': _formatPlayCount(wyRead(item, 'playCount')),
            'id': wyString(wyRead(item, 'id')),
            'author': wyRead(wyRead(item, 'creator'), 'nickname'),
            'name': wyRead(item, 'name'),
            'time': wyTruthy(wyRead(item, 'createTime'))
                ? dateFormat(wyRead(item, 'createTime'), 'Y-M-D')
                : '',
            'img': wyRead(item, 'coverImgUrl'),
            'grade': wyRead(item, 'grade'),
            'total': wyRead(item, 'trackCount'),
            'desc': wyRead(item, 'description'),
            'source': 'wy',
          },
        )
        .toList();
  }

  Future<List<Map<String, dynamic>>> getTag([int tryNum = 0]) async {
    _requestObjTags?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    final obj = _requestObjTags = httpFetch(
      'https://music.163.com/weapi/playlist/catalogue',
      RequestOptions(method: 'post', form: weapi(<String, dynamic>{})),
    );
    final resp = await obj.promise;
    final body = resp.body;
    if (wyRead(body, 'code') != successCode) return getTag(++tryNum);
    return filterTagInfo(body);
  }

  List<Map<String, dynamic>> filterTagInfo(dynamic body) {
    final raw = wyRead(body, 'sub');
    final categories = wyRead(body, 'categories');
    final Iterable<dynamic> sub;
    if (raw is List) {
      sub = raw;
    } else if (raw is String) {
      sub = raw.runes.map(String.fromCharCode);
    } else {
      throw ArgumentError('sub is not iterable');
    }
    final subList = <String, List<Map<String, dynamic>>>{};
    for (final item in sub) {
      final category = wyString(wyRead(item, 'category'));
      (subList[category] ??= []).add({
        'parent_id': wyRead(categories, category),
        'parent_name': wyRead(categories, category),
        'id': wyRead(item, 'name'),
        'name': wyRead(item, 'name'),
        'source': 'wy',
      });
    }
    return [
      for (final key in _keys(categories))
        {
          'name': wyRead(categories, key),
          'list': subList.containsKey(key)
              ? subList[key]
              : key == 'toString'
              ? _objectTag
              : wyMissing,
          'source': 'wy',
        },
    ];
  }

  Future<List<Map<String, dynamic>>> getHotTag([int tryNum = 0]) async {
    _requestObjHotTags?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    final obj = _requestObjHotTags = httpFetch(
      'https://music.163.com/weapi/playlist/hottags',
      RequestOptions(method: 'post', form: weapi(<String, dynamic>{})),
    );
    final resp = await obj.promise;
    final body = resp.body;
    if (wyRead(body, 'code') != successCode) return getTag(++tryNum);
    return filterHotTagInfo(wyRead(body, 'tags'));
  }

  List<Map<String, dynamic>> filterHotTagInfo(dynamic rawList) {
    return (rawList as List)
        .map(
          (item) => <String, dynamic>{
            'id': wyRead(wyRead(item, 'playlistTag'), 'name'),
            'name': wyRead(wyRead(item, 'playlistTag'), 'name'),
            'source': 'wy',
          },
        )
        .toList();
  }

  @override
  Future<Map<String, dynamic>> getTags([int tryNum = 0]) async {
    final r = await Future.wait([getTag(), getHotTag()], eagerError: true);
    return {'tags': r[0], 'hotTag': r[1], 'source': 'wy'};
  }

  @override
  Future<Map<String, dynamic>> search(
    String text,
    int page, [
    dynamic limit = 20,
    int retryNum = 0,
  ]) async {
    if (limit is LegacyUndefined) limit = 20;
    final resp = await eapiRequest('/api/cloudsearch/pc', {
      's': text,
      'type':
          1000,
      'limit': limit,
      'total': page == 1,
      'offset': wyNumber(limit) * (page - 1),
    }).promise;
    final body = resp.body;
    if (!wyEqual(wyRead(body, 'code'), successCode)) {
      throw Exception('filed');
    }
    return {
      'list': filterList(wyRead(wyRead(body, 'result'), 'playlists')),
      'limit': limit,
      'total': wyRead(wyRead(body, 'result'), 'playlistCount'),
      'source': 'wy',
    };
  }
}

final songList = WySongList();
