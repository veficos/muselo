import '../../legacy_json.dart';
import '../../legacy_string.dart' show legacyJsonNumber, legacyString;
import '../../../config/legacy_values.dart' show legacyTruthy, legacyParseInt;

import '../../common.dart' show formatPlayTime, sizeFormate, dateFormat;
import '../../index.dart' show decodeName, formatPlayCount;
import '../../request.dart';
import '../base.dart';
import '../../legacy_undefined.dart';
import 'inf_sign.dart';
import 'util.dart';

const _iphoneUa =
    'Mozilla/5.0 (iPhone; CPU iPhone OS 9_1 like Mac OS X) AppleWebKit/601.1.46 (KHTML, like Gecko) Version/9.0 Mobile/13B143 Safari/601.1';
const _iphone11Ua =
    'Mozilla/5.0 (iPhone; CPU iPhone OS 11_0 like Mac OS X) AppleWebKit/604.1.38 (KHTML, like Gecko) Version/11.0 Mobile/15A372 Safari/604.1';

String _pc(dynamic v) {
  if (v is num) return formatPlayCount(v);
  final n = num.tryParse('$v');
  return n == null ? '${v ?? ''}' : formatPlayCount(n);
}

final _undefined = Object();
final _nanKey = Object();
dynamic _read(dynamic value, String key) {
  if (value == null || identical(value, _undefined)) {
    throw const FormatException('Cannot read missing value');
  }
  return value is Map && value.containsKey(key) ? value[key] : _undefined;
}

dynamic _at(dynamic value, int index) {
  if (value == null || identical(value, _undefined)) {
    throw const FormatException('Cannot index missing value');
  }
  if (value is List) return index < value.length ? value[index] : _undefined;
  if (value is String) return index < value.length ? value[index] : _undefined;
  return _read(value, '$index');
}

bool _truthy(dynamic value) =>
    !identical(value, _undefined) && legacyTruthy(value);
num _number(dynamic value) =>
    identical(value, _undefined) ? double.nan : legacyJsonNumber(value);
String _text(dynamic value) =>
    identical(value, _undefined) ? 'undefined' : legacyString(value);
dynamic _out(dynamic value) => identical(value, _undefined) ? null : value;
Object? _setKey(dynamic value) => value is num && value.isNaN ? _nanKey : value;
String _name(dynamic value) =>
    _truthy(value) ? decodeName(value as String) : '';
dynamic _picture(dynamic value) => _truthy(value)
    ? (value as String).replaceFirst('{size}', '240')
    : _out(value);

class KgSongList extends SongListApi {
  RequestObj? _requestObjTags;
  RequestObj? _requestObjListInfo;
  RequestObj? _requestObjList;
  RequestObj? _requestObjListRecommend;
  final int listDetailLimit = 10000;
  String? _currentTagId;
  Map<String, dynamic>? _currentTagInfo;
  bool _currentTagInited = false;
  final Map<String, dynamic> cache = {};

  final _listData = RegExp(r'global\.data = (\[.+\]);');
  final _listInfo = RegExp(
    r'''global = {[\s\S]+?name: "(.+)"[\s\S]+?pic: "(.+)"[\s\S]+?};''',
  );
  final _listDetailLink = RegExp(r'^.+\/(\d+)\.html(?:\?.*|&.*$|#.*$|$)');

  @override
  List<Map<String, dynamic>> get sortList => const [
    {'name': '推荐', 'tid': 'recommend', 'id': '5'},
    {'name': '最热', 'tid': 'hot', 'id': '6'},
    {'name': '最新', 'tid': 'new', 'id': '7'},
    {'name': '热藏', 'tid': 'hot_collect', 'id': '3'},
    {'name': '飙升', 'tid': 'rise', 'id': '8'},
  ];

  Future<List> getSongListDetailByGlobalSpecialId(
    String id,
    int page, [
    dynamic limit = 100,
    int retry = 0,
  ]) async {
    if (++retry > 2) throw Exception('failed');
    final params =
        'specialid=0&need_sort=1&module=CloudMusic&clientver=11409&pagesize=${_text(limit)}&global_collection_id=$id&userid=0&page=$page&type=1&area_code=1&appid=1005';
    final body = (await httpFetch(
      'http://pubsongscdn.tx.kugou.com/v2/get_other_list_file?$params&signature=${signatureParams(params)}',
      RequestOptions(cache: 'default'),
    ).promise).body;
    final info = body is Map
        ? (body['data'] is Map ? body['data']['info'] : null)
        : null;
    if (info == null)
      return getSongListDetailByGlobalSpecialId(id, page, limit, retry);
    return info as List;
  }

  String? parseHtmlDesc(String html) {
    const prefix =
        '<div class="pc_specail_text pc_singer_tab_content" id="specailIntroduceWrap">';
    var index = html.indexOf(prefix);
    if (index < 0) return null;
    final afterStr = html.substring(index + prefix.length);
    index = afterStr.indexOf('</div>');
    if (index < 0) return null;
    return decodeName(afterStr.substring(0, index));
  }

  Future<Map<String, dynamic>> getListDetailBySpecialId(
    String id, [
    int page = 1,
    int tryNum = 0,
  ]) async {
    if (tryNum > 2) throw Exception('try max num');
    final body = (await httpFetch(getSongListDetailUrl(id)).promise).rawBody;
    final listData = _listData.firstMatch(body);
    final listInfo = _listInfo.firstMatch(body);
    if (listData == null) return getListDetailBySpecialId(id, page, tryNum + 1);
    final list = await getMusicInfos(
      legacyJsonDecode(listData.group(1)!) as List,
    );
    return {
      'list': list,
      'page': 1,
      'limit': 10000,
      'total': list.length,
      'source': 'kg',
      'info': {
        'name': listInfo?.group(1),
        'img': listInfo?.group(2),
        'desc': parseHtmlDesc(body),
      },
    };
  }

  String getInfoUrl([String? tagId]) => tagId != null && tagId.isNotEmpty
      ? 'http://www2.kugou.kugou.com/yueku/v9/special/getSpecial?is_smarty=1&cdn=cdn&t=5&c=$tagId'
      : 'http://www2.kugou.kugou.com/yueku/v9/special/getSpecial?is_smarty=1&';

  String getSongListUrl(String sortId, String? tagId, int page) =>
      'http://www2.kugou.kugou.com/yueku/v9/special/getSpecial?is_ajax=1&cdn=cdn&t=$sortId&c=${tagId ?? ''}&p=$page';

  String getSongListDetailUrl(String id) =>
      'http://www2.kugou.kugou.com/yueku/v9/special/single/$id-5-9999.html';

  List<Map<String, dynamic>> filterInfoHotTag(dynamic rawData) {
    final result = <Map<String, dynamic>>[];
    if (rawData is! Map || rawData['status'] != 1) return result;
    final data = rawData['data'];
    final values = data is Map ? data.values : (data is List ? data : const []);
    for (final tag in values) {
      result.add({
        'id': tag['special_id'],
        'name': tag['special_name'],
        'source': 'kg',
      });
    }
    return result;
  }

  List<Map<String, dynamic>> filterTagInfo(Map rawData) {
    final result = <Map<String, dynamic>>[];
    for (final e in rawData.entries) {
      result.add({
        'name': e.key,
        'list': (e.value['data'] as List)
            .map(
              (tag) => <String, dynamic>{
                'parent_id': tag['parent_id'],
                'parent_name': tag['pname'],
                'id': tag['id'],
                'name': tag['name'],
                'source': 'kg',
              },
            )
            .toList(),
      });
    }
    return result;
  }

  Future<List<Map<String, dynamic>>> getSongList(
    String sortId,
    String? tagId,
    int page, [
    int tryNum = 0,
  ]) async {
    _requestObjList?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    _requestObjList = httpFetch(getSongListUrl(sortId, tagId, page));
    final body = (await _requestObjList!.promise).body;
    if (body is! Map || body['status'] != 1)
      return getSongList(sortId, tagId, page, tryNum + 1);
    return filterList(body['special_db'] as List);
  }

  Future<List<Map<String, dynamic>>> getSongListRecommend([
    int tryNum = 0,
  ]) async {
    _requestObjListRecommend?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    _requestObjListRecommend = httpFetch(
      'http://everydayrec.service.kugou.com/guess_special_recommend',
      RequestOptions(
        method: 'post',
        headers: {'User-Agent': 'KuGou2012-8275-web_browser_event_handler'},
        body: {
          'appid': 1001,
          'clienttime': 1566798337219,
          'clientver': 8275,
          'key': 'f1f93580115bb106680d2375f8032d96',
          'mid': '21511157a05844bd085308bc76ef3343',
          'platform': 'pc',
          'userid': '262643156',
          'return_min': 6,
          'return_max': 15,
        },
      ),
    );
    final body = (await _requestObjListRecommend!.promise).body;
    if (body is! Map || body['status'] != 1)
      return getSongListRecommend(tryNum + 1);
    return filterList(body['data']['special_list'] as List);
  }

  List<Map<String, dynamic>> filterList(List rawData) => rawData
      .map(
        (item) => <String, dynamic>{
          'play_count':
              (item['total_play_count'] != null &&
                  '${item['total_play_count']}'.isNotEmpty)
              ? item['total_play_count']
              : _pc(item['play_count']),
          'id': 'id_${item['specialid']}',
          'author': item['nickname'],
          'name': item['specialname'],
          'time': dateFormat(
            item['publish_time'] ?? item['publishtime'],
            'Y-M-D',
          ),
          'img': legacyTruthy(legacyProperty(item, 'img'))
              ? legacyProperty(item, 'img')
              : legacyProperty(item, 'imgurl'),
          'total': item['songcount'],
          'grade': item['grade'],
          'desc': item['intro'],
          'source': 'kg',
        },
      )
      .toList();

  Future<dynamic> createHttp(
    String url, [
    RequestOptions? options,
    int retryNum = 0,
  ]) async {
    if (retryNum > 2) throw const FormatException('try max num');
    if (options == null) throw const FormatException('Missing request options');
    options.cache = 'default';
    late HttpResponse result;
    try {
      result = await httpFetch(url, options).promise;
    } catch (_) {
      return createHttp(url, options, retryNum + 1);
    }
    if (result.statusCode != 200) return createHttp(url, options, retryNum + 1);
    final body = result.body;
    var code = _read(body, 'error_code');
    if (identical(code, _undefined)) code = _read(body, 'errcode');
    if (identical(code, _undefined)) code = _read(body, 'err_code');
    if (code is! num || code != 0)
      return createHttp(url, options, retryNum + 1);
    final data = _read(body, 'data');
    if (_truthy(data)) return data;
    final info = _read(body, 'info');
    return info is List ? body : _out(info);
  }

  List<Future<List>> createTask(List<Map<String, dynamic>> hashs) {
    final data = {
      'area_code': '1',
      'show_privilege': 1,
      'show_album_info': '1',
      'is_publish': '',
      'appid': 1005,
      'clientver': 11451,
      'mid': '1',
      'dfid': '-',
      'clienttime': DateTime.now().millisecondsSinceEpoch,
      'key': 'OIlwieks28dk2k092lksi2UIkp',
      'fields':
          'album_info,author_name,audio_info,ori_audio_name,base,songname',
    };
    final tasks = <Map<String, dynamic>>[];
    var list = hashs;
    while (list.isNotEmpty) {
      tasks.add({
        'data': list.sublist(0, list.length < 100 ? list.length : 100),
        ...data,
      });
      if (list.length < 100) break;
      list = list.sublist(100);
    }
    const url = 'http://gateway.kugou.com/v2/album_audio/audio';
    return tasks
        .map(
          (task) => createHttp(
            url,
            RequestOptions(
              method: 'POST',
              body: task,
              headers: {
                'KG-THash': '13a3164',
                'KG-RC': '1',
                'KG-Fake': '0',
                'KG-RF': '00869891',
                'User-Agent':
                    'Android712-AndroidPhone-11451-376-0-FeeCacheUpdate-wifi',
                'x-router': 'kmr.service.kugou.com',
              },
            ),
          ).then((data) => (data as List).map((s) => _at(s, 0)).toList()),
        )
        .toList();
  }

  Future<List<Map<String, dynamic>>> getMusicInfos(List list) async {
    final hashs = deDuplication(list).map((item) {
      final hash = _read(item, 'hash');
      return <String, dynamic>{if (!identical(hash, _undefined)) 'hash': hash};
    }).toList();
    final datas = await Future.wait(createTask(hashs), eagerError: true);
    return filterData2(datas.expand((e) => e).toList());
  }

  Map<String, String> _kgCmdHeaders() => {
    'KG-RC': '1',
    'KG-THash': 'network_super_call.cpp:3676261689:379',
    'User-Agent': '',
  };

  Future<Map<String, dynamic>> getUserListDetailByCode(String id) async {
    final songInfo = await createHttp(
      'http://t.kugou.com/command/',
      RequestOptions(
        method: 'POST',
        headers: _kgCmdHeaders(),
        body: {
          'appid': 1001,
          'clientver': 9020,
          'mid': '21511157a05844bd085308bc76ef3343',
          'clienttime': 640612895,
          'key': '36164c4015e704673c588ee202b9ecb8',
          'data': id,
        },
      ),
    );
    dynamic songList;
    final info = songInfo['info'];
    if (info['type'] == 2 &&
        (info['global_collection_id'] == null ||
            '${info['global_collection_id']}'.isEmpty)) {
      return getListDetailBySpecialId('${info['id']}');
    }
    if (info['global_collection_id'] != null &&
        '${info['global_collection_id']}'.isNotEmpty)
      return getUserListDetail2('${info['global_collection_id']}');
    if (info['userid'] != null) {
      songList = await createHttp(
        'http://www2.kugou.kugou.com/apps/kucodeAndShare/app/',
        RequestOptions(
          method: 'POST',
          headers: _kgCmdHeaders(),
          body: {
            'appid': 1001,
            'clientver': 9020,
            'mid': '21511157a05844bd085308bc76ef3343',
            'clienttime': 640612895,
            'key': '36164c4015e704673c588ee202b9ecb8',
            'data': {
              'id': info['id'],
              'type': 3,
              'userid': info['userid'],
              'collect_type': 0,
              'page': 1,
              'pagesize': info['count'],
            },
          },
        ),
      );
    }
    final list = await getMusicInfos((songList ?? songInfo['list']) as List);
    final imgSize = info['img_size'];
    return {
      'list': list,
      'page': 1,
      'limit': info['count'],
      'total': list.length,
      'source': 'kg',
      'info': {
        'name': info['name'],
        'img': (imgSize != null && '$imgSize'.isNotEmpty)
            ? '$imgSize'.replaceFirst('{size}', '240')
            : info['img'],
        'author': info['username'],
      },
    };
  }

  Future<Map<String, dynamic>> getUserListDetail3(
    String chain,
    int page,
  ) async {
    final songInfo = await createHttp(
      'http://m.kugou.com/schain/transfer?pagesize=$listDetailLimit&chain=$chain&su=1&page=$page&n=0.7928855356604456',
      RequestOptions(headers: {'User-Agent': _iphoneUa}),
    );
    if (songInfo['list'] == null) {
      if (songInfo['global_collection_id'] != null) {
        final gid = '${songInfo['global_collection_id']}';
        return getListDetailByGcidChain(
          gid,
          chain,
        ).catchError((_) => getUserListDetail2(gid));
      }
      return getUserListDetail4(
        songInfo,
        chain,
        page,
      ).catchError((_) => getUserListDetail5(chain));
    }
    final list = await getMusicInfos(songInfo['list'] as List);
    return {
      'list': list,
      'page': 1,
      'limit': listDetailLimit,
      'total': list.length,
      'source': 'kg',
      'info': {
        'name': songInfo['info']['name'],
        'img': songInfo['info']['img'],
        'author': songInfo['info']['username'],
      },
    };
  }

  List deDuplication(List datas) {
    final ids = <Object?>{};
    return datas.where((d) => ids.add(_setKey(_read(d, 'hash')))).toList();
  }

  Future<String?> decodeGcid(String gcid) async {
    const params =
        'dfid=-&appid=1005&mid=0&clientver=20109&clienttime=640612895&uuid=-';
    final body = {
      'ret_info': 1,
      'data': [
        {'id': gcid, 'id_type': 2},
      ],
    };
    final result = await createHttp(
      'https://t.kugou.com/v1/songlist/batch_decode?$params&signature=${signatureParams(params, 'android', legacyJsonEncode(body))}',
      RequestOptions(
        method: 'POST',
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 10; HUAWEI HMA-AL00) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/83.0.4103.106 Mobile Safari/537.36',
          'Referer': 'https://m.kugou.com/',
        },
        body: body,
      ),
    );
    return result['list'][0]['global_collection_id']?.toString();
  }

  Future<Map<String, dynamic>> getUserListDetailByLink(
    Map body,
    String link,
  ) async {
    final listInfo = _at(body['info'], 0);
    dynamic total = _read(listInfo, 'count');
    if (_number(total) == double.infinity)
      throw const FormatException('Unbounded list count');
    final tasks = <Future<List>>[];
    var page = 0;
    while (_truthy(total)) {
      final limit = _number(total) > 90 ? 90 : total;
      total = _number(total) - _number(limit);
      page += 1;
      tasks.add(
        createHttp(
          link
              .replaceFirst(RegExp(r'pagesize=\d+'), 'pagesize=${_text(limit)}')
              .replaceFirst(RegExp(r'page=\d+'), 'page=$page'),
          RequestOptions(headers: {'User-Agent': _iphoneUa, 'Referer': link}),
        ).then((data) => data['list']['info'] as List),
      );
    }
    final datas = await Future.wait(tasks, eagerError: true);
    final result = await getMusicInfos(datas.expand((e) => e).toList());
    final pic = listInfo['pic'];
    return {
      'list': result,
      'page': page,
      'limit': listDetailLimit,
      'total': result.length,
      'source': 'kg',
      'info': {
        'name': listInfo['name'],
        'img': _picture(pic),
        'author': listInfo['list_create_username'],
      },
    };
  }

  Future<List> createGetListDetail2Task(String id, dynamic total) async {
    final tasks = <Future<List>>[];
    var page = 0;
    if (_number(total) == double.infinity)
      throw const FormatException('Unbounded list count');
    final limit = _number(total) > 300 ? 300 : total;
    while (_number(total) > 0) {
      total = _number(total) - _number(limit);
      page += 1;
      tasks.add(getSongListDetailByGlobalSpecialId(id, page, limit));
    }
    return (await Future.wait(
      tasks,
      eagerError: true,
    )).expand((e) => e).toList();
  }

  Map<String, String> _m3wsHeaders(String mid) => {
    'mid': mid,
    'Referer': 'https://m3ws.kugou.com/share/index.php',
    'User-Agent': _iphone11Ua,
    'dfid': '-',
    'clienttime': mid,
  };

  Future<Map<String, dynamic>> getListDetailByGcidChain(
    String id,
    String chain,
  ) async {
    String params(int pagesize, int page) =>
        'srcappid=2919&clientver=20000&clienttime=1789566751657&mid=1789566751657&uuid=1789566751657&dfid=-&listid=15&type=0&pagesize=$pagesize&global_collection_id=$id&page=$page&share_type=collect&appid=1058&chain=$chain';
    final p1 = params(50, 1);
    final data = await createHttp(
      'https://m3ws.kugou.com/v2/zlist/list?$p1&signature=${signatureParams(p1, 'web')}',
      RequestOptions(headers: _m3wsHeaders('1586163263991')),
    );
    final info = _at(data['info'], 0);
    if (!_truthy(info)) throw const FormatException('get list error');
    final tasks = <Future<List>>[Future.value(data['list']['info'] as List)];
    var page = 1;
    final totalPage = (_number(_read(info, 'count')) / 50).ceilToDouble();
    if (totalPage == double.infinity)
      throw const FormatException('Unbounded list count');
    while (page < totalPage) {
      page += 1;
      final p = params(50, page);
      tasks.add(
        createHttp(
          'https://m3ws.kugou.com/v2/zlist/list?$p&signature=${signatureParams(p, 'web')}',
          RequestOptions(headers: _m3wsHeaders('1586163263991')),
        ).then((d) => d['list']['info'] as List),
      );
    }
    final hashs = (await Future.wait(
      tasks,
      eagerError: true,
    )).expand((e) => e).toList();
    final list = await getMusicInfos(hashs);
    final pic = info['pic'];
    return {
      'list': list,
      'page': 1,
      'limit': listDetailLimit,
      'total': info['count'],
      'source': 'kg',
      'info': {
        'name': info['name'],
        'img': _picture(pic),
        'desc': info['intro'],
        'author': info['list_create_username'],
      },
    };
  }

  Future<Map<String, dynamic>> getUserListDetail2(
    String globalCollectionId,
  ) async {
    final id = globalCollectionId;
    if (id.length > 1000) throw Exception('get list error');
    final params =
        'appid=1058&specialid=0&global_specialid=$id&format=jsonp&srcappid=2919&clientver=20000&clienttime=1586163242519&mid=1586163242519&uuid=1586163242519&dfid=-';
    final info = await createHttp(
      'https://mobiles.kugou.com/api/v5/special/info_v2?$params&signature=${signatureParams(params, 'web')}',
      RequestOptions(headers: _m3wsHeaders('1586163242519')),
    );
    final songInfo = await createGetListDetail2Task(
      id,
      _read(info, 'songcount'),
    );
    final list = await getMusicInfos(songInfo);
    final img = info['imgurl'];
    return {
      'list': list,
      'page': 1,
      'limit': listDetailLimit,
      'total': list.length,
      'source': 'kg',
      'info': {
        'name': info['specialname'],
        'img': img != null && '$img'.isNotEmpty
            ? '$img'.replaceFirst('{size}', '240')
            : img,
        'desc': info['intro'],
        'author': info['nickname'],
        'play_count': _pc(info['playcount']),
      },
    };
  }

  Future<dynamic> getListInfoByChain(String chain) async {
    if (cache.containsKey(chain)) return cache[chain];
    final body = (await httpFetch(
      'https://m.kugou.com/share/?chain=$chain&id=$chain',
      RequestOptions(
        headers: {
          'User-Agent':
              'Mozilla/5.0 (iPhone; CPU iPhone OS 13_2_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/13.0.3 Mobile/15E148 Safari/604.1',
        },
      ),
    ).promise).rawBody;
    final m = RegExp(r'var\sphpParam\s=\s({.+?});').firstMatch(body);
    final result = m == null ? null : legacyJsonDecode(m.group(1)!);
    cache[chain] = result;
    return result;
  }

  Future<dynamic> getUserListDetailByPcChain(String chain) async {
    final key = '${chain}_pc_list';
    if (cache.containsKey(key)) return cache[key];
    final body = (await httpFetch(
      'http://www.kugou.com/share/$chain.html',
      RequestOptions(
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/86.0.4240.198 Safari/537.36',
        },
      ),
    ).promise).rawBody;
    final m = RegExp(r'var\sdataFromSmarty\s=\s(\[.+?\])').firstMatch(body);
    final raw = m == null ? null : legacyJsonDecode(m.group(1)!);
    cache[chain] = raw;
    if (raw is! List) throw const FormatException('Missing song list data');
    return getMusicInfos(raw);
  }

  Future<List<Map<String, dynamic>>> getUserListDetailById(
    dynamic id,
    int page,
    int limit,
  ) async {
    final signature = infSign({
      'appid': 1058,
      'type': 0,
      'module': 'playlist',
      'page': page,
      'pagesize': limit,
      'specialid': id,
    });
    final info = await createHttp(
      'https://pubsongscdn.kugou.com/v2/get_other_list_file?srcappid=2919&clientver=20000&appid=1058&type=0&module=playlist&page=$page&pagesize=$limit&specialid=$id&signature=$signature',
      RequestOptions(
        headers: {
          'Referer': 'https://m3ws.kugou.com/share/index.php',
          'User-Agent': _iphone11Ua,
          'dfid': '-',
        },
      ),
    );
    return getMusicInfos(info['info'] as List);
  }

  Future<Map<String, dynamic>> getUserListDetail4(
    dynamic songInfo,
    String chain,
    int page,
  ) async {
    const limit = 100;
    final r = await Future.wait([
      getListInfoByChain(chain),
      getUserListDetailById(songInfo['id'], page, limit),
    ], eagerError: true);
    final listInfo = r[0];
    final list = r[1] as List;
    final img = listInfo['imgurl'];
    return {
      'list': list,
      'page': page,
      'limit': limit,
      'total': list.length,
      'source': 'kg',
      'info': {
        'name': listInfo['specialname'],
        'img': img != null && '$img'.isNotEmpty
            ? '$img'.replaceFirst('{size}', '240')
            : img,
        'author': listInfo['nickname'],
      },
    };
  }

  Future<Map<String, dynamic>> getUserListDetail5(String chain) async {
    final r = await Future.wait([
      getListInfoByChain(chain),
      getUserListDetailByPcChain(chain),
    ], eagerError: true);
    final listInfo = r[0];
    final list = r[1] as List;
    final img = _read(listInfo, 'imgurl');
    return {
      'list': list,
      'page': 1,
      'limit': listDetailLimit,
      'total': list.length,
      'source': 'kg',
      'info': {
        'name': _out(_read(listInfo, 'specialname')),
        'img': _picture(img),
        'author': _out(_read(listInfo, 'nickname')),
      },
    };
  }

  String _gcid(String s) => s.replaceFirstMapped(
    RegExp(r'^.*?global_collection_id=(\w+)(?:&.*$|#.*$|$)'),
    (m) => m.group(1)!,
  );
  String _chain(String s) => s.replaceFirstMapped(
    RegExp(r'^.*?chain=(\w+)(?:&.*$|#.*$|$)'),
    (m) => m.group(1)!,
  );
  String _htmlId(String s) => s.replaceFirstMapped(
    RegExp(r'.+\/(\w+).html(?:\?.*|&.*$|#.*$|$)'),
    (m) => m.group(1)!,
  );

  Future<Map<String, dynamic>?> _handleLink(
    String link,
    int page,
    int retryNum, {
    required bool isLocation,
  }) async {
    if (link.contains('global_collection_id') && link.contains('chain'))
      return getListDetailByGcidChain(_gcid(link), _chain(link));
    if (link.contains('chain=')) return getUserListDetail3(_chain(link), page);
    if (link.contains('gcid_')) {
      final gcid = RegExp(r'gcid_\w+').firstMatch(link)?.group(0);
      if (gcid != null) {
        final gid = await decodeGcid(gcid);
        if (gid != null && gid.isNotEmpty) return getUserListDetail2(gid);
      }
    }
    if (link.contains('.html')) {
      if (link.contains('zlist.html')) {
        var l = link.replaceFirstMapped(
          RegExp(r'^(.*)zlist\.html'),
          (_) => 'https://m3ws.kugou.com/zlist/list',
        );
        if (l.contains('pagesize')) {
          l = l
              .replaceFirst('pagesize=30', 'pagesize=$listDetailLimit')
              .replaceFirst('page=1', 'page=$page');
        } else {
          l += '&pagesize=$listDetailLimit&page=$page';
        }
        if (isLocation) return getUserListDetail(l, page, retryNum + 1);
        return {'__link': l};
      } else if (isLocation || !link.contains('song.html')) {
        return getUserListDetail3(_htmlId(link), page);
      }
    }
    if (link.contains('global_collection_id'))
      return getUserListDetail2(_gcid(link));
    return null;
  }

  Future<Map<String, dynamic>> getUserListDetail(
    String link,
    int page, [
    int retryNum = 0,
  ]) async {
    if (retryNum > 3) throw Exception('link try max num');
    if (link.contains('#')) link = link.replaceFirst(RegExp(r'#.*$'), '');
    final handled = await _handleLink(link, page, retryNum, isLocation: false);
    if (handled != null) {
      if (handled.containsKey('__link')) {
        link = handled['__link'] as String;
      } else {
        return handled;
      }
    }
    final resp = await httpFetch(
      link,
      RequestOptions(headers: {'User-Agent': _iphoneUa, 'Referer': link}),
    ).promise;
    if (resp.statusCode > 400)
      return getUserListDetail(link, page, retryNum + 1);
    final location = resp.url;
    if (location.split('?')[0] != link.split('?')[0]) {
      final r = await _handleLink(location, page, retryNum, isLocation: true);
      if (r != null) return r;
    }
    final body = resp.body;
    if (body is String) {
      return getUserListDetail2(
        body.replaceFirstMapped(
          RegExp(r'''^[\s\S]+?"global_collection_id":"(\w+)"[\s\S]+?$'''),
          (m) => m.group(1)!,
        ),
      );
    }
    if (body is! Map || body['errcode'] != 0)
      return getUserListDetail(link, page, retryNum + 1);
    return getUserListDetailByLink(body, link);
  }

  /// 获取歌曲列表内的音乐
  @override
  Future<Map<String, dynamic>> getListDetail(
    String id,
    int page, [
    int tryNum = 0,
  ]) {
    if (id.contains('special/single/')) {
      id = id.replaceFirstMapped(_listDetailLink, (m) => m.group(1)!);
    } else if (RegExp(r'https?:').hasMatch(id)) {
      return getUserListDetail(
        id.replaceFirst(RegExp(r'^.*?http'), 'http'),
        page,
      );
    } else if (RegExp(r'^\d+$').hasMatch(id)) {
      return getUserListDetailByCode(id);
    } else if (id.startsWith('id_')) {
      id = id.replaceFirst('id_', '');
    }
    return getListDetailBySpecialId(id, page);
  }

  List<Map<String, dynamic>> filterData2(List rawList) {
    final ids = <Object?>{};
    final list = <Map<String, dynamic>>[];
    for (final item in rawList) {
      if (!_truthy(item)) continue;
      final ai = _read(item, 'audio_info');
      final id = _read(ai, 'audio_id');
      if (!ids.add(_setKey(id))) continue;
      final types = <Map<String, dynamic>>[];
      final types0 = <String, dynamic>{};
      void add(String sizeKey, String hashKey, String type) {
        final rawSize = _read(ai, sizeKey);
        if (rawSize == '0') return;
        final size = sizeFormate(legacyParseInt(_text(rawSize)));
        final hash = _out(_read(ai, hashKey));
        types.add({'type': type, 'size': size, 'hash': hash});
        types0[type] = {'size': size, 'hash': hash};
      }

      add('filesize', 'hash', '128k');
      add('filesize_320', 'hash_320', '320k');
      add('filesize_flac', 'hash_flac', 'flac');
      add('filesize_high', 'hash_high', 'flac24bit');
      final album = _read(item, 'album_info');
      list.add({
        'singer': _name(_read(item, 'author_name')),
        'name': _name(_read(item, 'songname')),
        'albumName': _name(_read(album, 'album_name')),
        'albumId': _out(_read(album, 'album_id')),
        'songmid': _out(id),
        'source': 'kg',
        'interval': formatPlayTime(
          legacyParseInt(_text(_read(ai, 'timelength'))) / 1000,
        ),
        'img': null,
        'lrc': null,
        'hash': _out(_read(ai, 'hash')),
        'otherSource': null,
        'types': types,
        '_types': types0,
        'typeUrl': <String, dynamic>{},
      });
    }
    return list;
  }

  Future<Map<String, dynamic>> getListInfo(
    String? tagId, [
    int tryNum = 0,
  ]) async {
    _requestObjListInfo?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    _requestObjListInfo = httpFetch(getInfoUrl(tagId));
    final body = (await _requestObjListInfo!.promise).body;
    if (body is! Map || body['status'] != 1)
      return getListInfo(tagId, tryNum + 1);
    final p = body['data']['params'];
    return {
      'limit': p['pagesize'],
      'page': p['p'],
      'total': p['total'],
      'source': 'kg',
    };
  }

  @override
  Future<Map<String, dynamic>> getList(
    String sortId,
    String tagId,
    int page, [
    int tryNum = 0,
  ]) async {
    final listFuture = getSongList(sortId, tagId, page);
    final Future<Map<String, dynamic>> infoFuture;
    if (_currentTagInited && _currentTagId == tagId) {
      infoFuture = Future.value(_currentTagInfo!);
    } else {
      infoFuture = getListInfo(tagId).then((info) {
        _currentTagInited = true;
        _currentTagId = tagId;
        _currentTagInfo = {...info};
        return info;
      });
    }
    Future<List<Map<String, dynamic>>>? recommendFuture;
    if (tagId.isEmpty && page == 1 && sortId == sortList[0]['id'])
      recommendFuture = getSongListRecommend();
    final results = await Future.wait<dynamic>([
      listFuture,
      infoFuture,
      if (recommendFuture != null) recommendFuture,
    ], eagerError: true);
    final list = results[0] as List<Map<String, dynamic>>;
    final info = results[1] as Map<String, dynamic>;
    if (recommendFuture != null)
      list.insertAll(0, results[2] as List<Map<String, dynamic>>);
    return {'list': list, ...info};
  }

  @override
  Future<Map<String, dynamic>> getTags([int tryNum = 0]) async {
    _requestObjTags?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    _requestObjTags = httpFetch(getInfoUrl());
    final body = (await _requestObjTags!.promise).body;
    if (body is! Map || body['status'] != 1) return getTags(tryNum + 1);
    return {
      'hotTag': filterInfoHotTag(body['data']['hotTag']),
      'tags': filterTagInfo(body['data']['tagids'] as Map),
      'source': 'kg',
    };
  }

  @override
  Future<Map<String, dynamic>> search(
    String text,
    int page, [
    dynamic limit = 20,
    int retryNum = 0,
  ]) async {
    if (limit is LegacyUndefined) limit = 20;
    final body = (await httpFetch(
      'http://msearchretry.kugou.com/api/v3/search/special?keyword=${Uri.encodeComponent(text)}&page=$page&pagesize=$limit&showtype=10&filter=0&version=7910&sver=2',
    ).promise).body;
    if (body is! Map || '${body['errcode']}' != '0') throw Exception('filed');
    return {
      'list': (body['data']['info'] as List)
          .map(
            (item) => <String, dynamic>{
              'play_count': _pc(item['playcount']),
              'id': 'id_${item['specialid']}',
              'author': item['nickname'],
              'name': item['specialname'],
              'time': dateFormat(item['publishtime'], 'Y-M-D'),
              'img': item['imgurl'],
              'grade': item['grade'],
              'desc': item['intro'],
              'total': item['songcount'],
              'source': 'kg',
            },
          )
          .toList(),
      'limit': limit,
      'total': body['data']['total'],
      'source': 'kg',
    };
  }
}
