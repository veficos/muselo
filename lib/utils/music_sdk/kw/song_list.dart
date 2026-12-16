import 'dart:math';

import '../../common.dart' show formatPlayTime;
import '../../index.dart' show decodeName;
import '../../request.dart';
import '../base.dart';
import '../../legacy_undefined.dart';
import 'album.dart';
import 'util.dart';

const _bdHeaders = {
  'User-Agent':
      'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/86.0.4240.198 Safari/537.36',
  'plat': 'h5',
};

class KwSongList extends SongListApi {
  RequestObj? _requestObjTags;
  RequestObj? _requestObjHotTags;
  RequestObj? _requestObjList;
  final int limitList = 36;
  final int limitSong = 1000;
  final int successCode = 200;
  final _listDetailLink = RegExp(
    r'^.+\/playlist(?:_detail)?\/(\d+)(?:\?.*|&.*$|#.*$|$)',
  );

  @override
  List<Map<String, dynamic>> get sortList => const [
    {'name': '最新', 'tid': 'new', 'id': 'new'},
    {'name': '最热', 'tid': 'hot', 'id': 'hot'},
  ];

  final tagsUrl =
      'http://wapi.kuwo.cn/api/pc/classify/playlist/getTagList?cmd=rcm_keyword_playlist&user=0&prod=kwplayer_pc_9.0.5.0&vipver=9.0.5.0&source=kwplayer_pc_9.0.5.0&loginUid=0&loginSid=0&appUid=76039576';
  final hotTagUrl =
      'http://wapi.kuwo.cn/api/pc/classify/playlist/getRcmTagList?loginUid=0&loginSid=0&appUid=76039576';

  String? getListUrl({
    required String sortId,
    String? id,
    String? type,
    required int page,
  }) {
    if (id == null) {
      return 'http://wapi.kuwo.cn/api/pc/classify/playlist/getRcmPlayList?loginUid=0&loginSid=0&appUid=76039576&&pn=$page&rn=$limitList&order=$sortId';
    }
    switch (type) {
      case '10000':
        return 'http://wapi.kuwo.cn/api/pc/classify/playlist/getTagPlayList?loginUid=0&loginSid=0&appUid=76039576&pn=$page&id=$id&rn=$limitList';
      case '43':
        return 'http://mobileinterfaces.kuwo.cn/er.s?type=get_pc_qz_data&f=web&id=$id&prod=pc';
    }
    return null;
  }

  String getListDetailUrl(String id, int page) =>
      'http://nplserver.kuwo.cn/pl.svc?op=getlistinfo&pid=$id&pn=${page - 1}&rn=$limitSong&encode=utf8&keyset=pl2012&identity=kuwo&pcmp4=1&vipver=MUSIC_9.0.5.0_W1&newver=1';

  Future<List<Map<String, dynamic>>> getTag([int tryNum = 0]) async {
    _requestObjTags?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    _requestObjTags = httpFetch(tagsUrl);
    final body = (await _requestObjTags!.promise).body;
    if (body is! Map || body['code'] != successCode) return getTag(tryNum + 1);
    return filterTagInfo(body['data'] as List);
  }

  Future<List<Map<String, dynamic>>> getHotTag([int tryNum = 0]) async {
    _requestObjHotTags?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    _requestObjHotTags = httpFetch(hotTagUrl);
    final body = (await _requestObjHotTags!.promise).body;
    if (body is! Map || body['code'] != successCode)
      return getHotTag(tryNum + 1);
    return filterInfoHotTag((body['data'] as List)[0]['data'] as List);
  }

  List<Map<String, dynamic>> filterInfoHotTag(List rawList) => rawList
      .map(
        (item) => <String, dynamic>{
          'id': '${item['id']}-${item['digest']}',
          'name': item['name'],
          'source': 'kw',
        },
      )
      .toList();

  List<Map<String, dynamic>> filterTagInfo(List rawList) => rawList
      .map(
        (type) => <String, dynamic>{
          'name': type['name'],
          'list': (type['data'] as List)
              .map(
                (item) => <String, dynamic>{
                  'parent_id': type['id'],
                  'parent_name': type['name'],
                  'id': '${item['id']}-${item['digest']}',
                  'name': item['name'],
                  'source': 'kw',
                },
              )
              .toList(),
        },
      )
      .toList();

  @override
  Future<Map<String, dynamic>> getList(
    String sortId,
    String tagId,
    int page, [
    int tryNum = 0,
  ]) async {
    _requestObjList?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    String? id;
    String? type;
    if (tagId.isNotEmpty) {
      final arr = tagId.split('-');
      id = arr[0];
      type = arr.length > 1 ? arr[1] : null;
    }
    final url = getListUrl(sortId: sortId, id: id, type: type, page: page);
    if (url == null) throw Exception('unsupported tag type');
    _requestObjList = httpFetch(url);
    final body = (await _requestObjList!.promise).body;
    if (id == null || type == '10000') {
      if (legacyProperty(body, 'code') != successCode)
        return getList(sortId, tagId, page, tryNum + 1);
      final data = body['data'];
      return {
        'list': filterList(data['data'] as List),
        'total': data['total'],
        'page': data['pn'],
        'limit': data['rn'],
        'source': 'kw',
      };
    } else if (body is! List || body.isEmpty) {
      return getList(sortId, tagId, page, tryNum + 1);
    }
    return {
      'list': filterList2(body),
      'total': 1000,
      'page': page,
      'limit': 1000,
      'source': 'kw',
    };
  }

  List<Map<String, dynamic>> filterList(List rawData) => rawData
      .map(
        (item) => <String, dynamic>{
          'play_count': formatPlayCount(item['listencnt']),
          'id': 'digest-${item['digest']}__${item['id']}',
          'author': item['uname'],
          'name': item['name'],
          'total': item['total'],
          'img': item['img'],
          'grade': (num.tryParse('${item['favorcnt']}') ?? 0) / 10,
          'desc': item['desc'],
          'source': 'kw',
        },
      )
      .toList();

  List<Map<String, dynamic>> filterList2(List rawData) {
    final list = <Map<String, dynamic>>[];
    const allowedTypes = ['songlist', 'list', 'album'];
    for (final group in rawData) {
      for (final item in (group['list'] as List? ?? const [])) {
        if (!allowedTypes.contains(item['type'])) continue;
        list.add({
          'play_count': item['play_count'] != null && item['play_count'] != ''
              ? formatPlayCount(item['listencnt'])
              : item['play_count'],
          'id': 'digest-${item['digest']}__${item['id']}',
          'author': item['uname'],
          'name': item['name'],
          'total': item['total'],
          'img': item['img'],
          'grade': item['favorcnt'] != null
              ? (num.tryParse('${item['favorcnt']}') ?? 0) / 10
              : null,
          'desc': item['desc'],
          'source': 'kw',
        });
      }
    }
    return list;
  }

  Map<String, dynamic> _detailResult(Map body, int page) => {
    'list': filterListDetail(body['musiclist'] as List),
    'page': page,
    'limit': body['rn'],
    'total': body['total'],
    'source': 'kw',
    'info': {
      'name': body['title'],
      'img': body['pic'],
      'desc': body['info'],
      'author': body['uname'],
      'play_count': formatPlayCount(body['playnum']),
    },
  };

  Future<Map<String, dynamic>> getListDetailDigest8(
    String id,
    int page, [
    int tryNum = 0,
  ]) async {
    if (tryNum > 2) throw Exception('try max num');
    final body = (await httpFetch(getListDetailUrl(id, page)).promise).body;
    if (body is! Map || body['result'] != 'ok')
      return getListDetail(id, page, tryNum + 1);
    return _detailResult(body, page);
  }

  Future<dynamic> getListDetailDigest5Info(String id, [int tryNum = 0]) async {
    if (tryNum > 2) throw Exception('try max num');
    final r = await httpFetch(
      'http://qukudata.kuwo.cn/q.k?op=query&cont=ninfo&node=$id&pn=0&rn=1&fmt=json&src=mbox&level=2',
    ).promise;
    if (r.statusCode != 200 || r.body is! Map || r.body['child'] == null)
      return getListDetail(id, tryNum + 1);
    final child = r.body['child'] as List;
    return child.isNotEmpty ? child[0]['sourceid'] : null;
  }

  Future<Map<String, dynamic>> getListDetailDigest5Music(
    String id,
    int page, [
    int tryNum = 0,
  ]) async {
    if (tryNum > 2) throw Exception('try max num');
    final body = (await httpFetch(
      'http://nplserver.kuwo.cn/pl.svc?op=getlistinfo&pid=$id&pn=${page - 1}}&rn=$limitSong&encode=utf-8&keyset=pl2012&identity=kuwo&pcmp4=1',
    ).promise).body;
    if (body is! Map || body['result'] != 'ok')
      return getListDetail(id, page, tryNum + 1);
    return _detailResult(body, page);
  }

  Future<Map<String, dynamic>> getListDetailDigest5(
    String id,
    int page,
    int retryNum,
  ) async {
    final detailId = await getListDetailDigest5Info(id, retryNum);
    if (detailId is Map) return Map<String, dynamic>.from(detailId);
    return getListDetailDigest5Music('$detailId', page, retryNum);
  }

  List<Map<String, dynamic>> filterBDListDetail(List rawList) {
    return rawList.map((item) {
      final types = <Map<String, dynamic>>[];
      final types0 = <String, dynamic>{};
      for (final info in (item['audios'] as List? ?? const [])) {
        final size = info['size']?.toString().toUpperCase();
        kwAddQualityType(types, types0, '${info['bitrate']}', size, size);
      }
      return <String, dynamic>{
        'singer': (item['artists'] as List? ?? const [])
            .map((s) => s['name'])
            .join('、'),
        'name': item['name'],
        'albumName': item['album'],
        'albumId': item['albumId'],
        'songmid': item['id'],
        'source': 'kw',
        'interval': formatPlayTime((num.tryParse('${item['duration']}') ?? 0)),
        'img': item['albumPic'],
        'releaseDate': item['releaseDate'],
        'lrc': null,
        'otherSource': null,
        'types': types.reversed.toList(),
        '_types': types0,
        'typeUrl': <String, dynamic>{},
      };
    }).toList();
  }

  String getReqId() {
    final r = Random();
    String t() =>
        ((65536 * (1 + r.nextDouble())).toInt()).toRadixString(16).substring(1);
    return List.generate(8, (_) => t()).join();
  }

  Future<Map<String, dynamic>?> getListDetailMusicListByBDListInfo(
    String id,
    String? source,
  ) async {
    dynamic infoData;
    try {
      infoData = (await httpFetch(
        'https://bd-api.kuwo.cn/api/service/playlist/info/$id?reqId=${getReqId()}&source=$source',
        RequestOptions(headers: {..._bdHeaders}),
      ).promise).body;
    } catch (_) {
      return legacyProperty(legacyUndefined, 'code');
    }
    if (infoData is! Map || '${infoData['code']}' != '200') return null;
    final d = infoData['data'];
    return {
      'name': d['name'],
      'img': d['pic'],
      'desc': d['description'],
      'author': d['creatorName'],
      'play_count': d['playNum'],
    };
  }

  Future<Map<String, dynamic>?> getListDetailMusicListByBDUserPub(
    String id,
  ) async {
    dynamic infoData;
    try {
      infoData = (await httpFetch(
        'https://bd-api.kuwo.cn/api/ucenter/users/pub/$id?reqId=${getReqId()}',
        RequestOptions(headers: {..._bdHeaders}),
      ).promise).body;
    } catch (_) {
      return null;
    }
    if (infoData is! Map || '${infoData['code']}' != '200') return null;
    final u = infoData['data']['userInfo'];
    return {
      'name': '${u['nickname']}喜欢的音乐',
      'img': u['headImg'],
      'desc': '',
      'author': u['nickname'],
      'play_count': '',
    };
  }

  Future<Map<String, dynamic>> getListDetailMusicListByBDList(
    String id,
    String? source,
    int page, [
    int tryNum = 0,
  ]) async {
    dynamic listData;
    try {
      listData = (await httpFetch(
        'https://bd-api.kuwo.cn/api/service/playlist/$id/musicList?reqId=${getReqId()}&source=$source&pn=$page&rn=$limitSong',
        RequestOptions(headers: {..._bdHeaders}),
      ).promise).body;
    } catch (_) {
      if (tryNum > 2) throw Exception('try max num');
      return getListDetailMusicListByBDList(id, source, page, tryNum + 1);
    }
    if (listData is! Map || listData['code'] != 200) throw Exception('failed');
    return {
      'list': filterBDListDetail(listData['data']['list'] as List),
      'page': page,
      'limit': listData['data']['pageSize'],
      'total': listData['data']['total'],
      'source': 'kw',
    };
  }

  Future<Map<String, dynamic>> getListDetailMusicListByBD(
    String id,
    int page,
  ) async {
    final uid = RegExp(r'uid=(\d+)').firstMatch(id)?.group(1);
    final listId = RegExp(r'playlistId=(\d+)').firstMatch(id)?.group(1);
    final source = RegExp(r'source=(\d+)').firstMatch(id)?.group(1);
    if (listId == null) throw Exception('failed');
    final listFuture = getListDetailMusicListByBDList(listId, source, page);
    Future<Map<String, dynamic>?> infoFuture = Future.value(null);
    switch (source) {
      case '4':
        infoFuture = getListDetailMusicListByBDListInfo(listId, source);
        break;
      case '5':
        infoFuture = getListDetailMusicListByBDUserPub(uid ?? listId);
        break;
    }
    late Map<String, dynamic> listData;
    Map<String, dynamic>? info;
    if (source == '4') {
      final results = await Future.wait<Map<String, dynamic>?>([
        listFuture,
        infoFuture,
      ], eagerError: true);
      listData = results[0]!;
      info = results[1];
    } else {
      listData = await listFuture;
      info = await infoFuture;
    }
    listData['info'] =
        info ??
        {'name': '', 'img': '', 'desc': '', 'author': '', 'play_count': ''};
    return listData;
  }

  @override
  Future<Map<String, dynamic>> getListDetail(
    String id,
    int page, [
    int tryNum = 0,
  ]) {
    if (RegExp(r'/bodian/').hasMatch(id))
      return getListDetailMusicListByBD(id, page);
    if (RegExp(r'[?&:/]').hasMatch(id)) {
      id = id.replaceFirstMapped(_listDetailLink, (m) => m.group(1)!);
    } else if (RegExp(r'^digest-').hasMatch(id)) {
      final parts = id.split('__');
      final digest = parts[0].replaceFirst('digest-', '');
      id = parts.length > 1 ? parts[1] : '';
      switch (digest) {
        case '8':
          break;
        case '13':
          return album.getAlbumListDetail(id, page, tryNum);
        case '5':
        default:
          return getListDetailDigest5(id, page, tryNum);
      }
    }
    return getListDetailDigest8(id, page, tryNum);
  }

  List<Map<String, dynamic>> filterListDetail(List rawData) {
    return rawData.map((item) {
      final types = <Map<String, dynamic>>[];
      final types0 = <String, dynamic>{};
      for (final i in '${item['N_MINFO'] ?? ''}'.split(';')) {
        final m = kwMInfoRxp.firstMatch(i);
        if (m == null) continue;
        final size = m.group(4)!;
        kwAddQualityType(types, types0, m.group(2), size, size.toUpperCase());
      }
      return <String, dynamic>{
        'singer': formatSinger(decodeName(item['artist'])),
        'name': decodeName(item['name']),
        'albumName': decodeName(item['album']),
        'albumId': item['albumid'],
        'songmid': item['id'],
        'source': 'kw',
        'interval': formatPlayTime(int.tryParse('${item['duration']}') ?? 0),
        'img': null,
        'lrc': null,
        'otherSource': null,
        'types': types.reversed.toList(),
        '_types': types0,
        'typeUrl': <String, dynamic>{},
      };
    }).toList();
  }

  @override
  Future<Map<String, dynamic>> getTags([int tryNum = 0]) async {
    final r = await Future.wait([getTag(), getHotTag()], eagerError: true);
    return {'tags': r[0], 'hotTag': r[1], 'source': 'kw'};
  }

  @override
  Future<Map<String, dynamic>> search(
    String text,
    int page, [
    dynamic limit = 20,
    int retryNum = 0,
  ]) async {
    if (limit is LegacyUndefined) limit = 20;
    final r = await httpFetch(
      'http://search.kuwo.cn/r.s?all=${Uri.encodeComponent(text)}&pn=${page - 1}&rn=$limit&rformat=json&encoding=utf8&ver=mbox&vipver=MUSIC_8.7.7.0_BCS37&plat=pc&devid=28156413&ft=playlist&pay=0&needliveshow=0',
    ).promise;
    final body = objStr2JSON(r.rawBody);
    return {
      'list': (body['abslist'] as List)
          .map(
            (item) => <String, dynamic>{
              'play_count': formatPlayCount(item['playcnt']),
              'id': item['playlistid'],
              'author': decodeName(item['nickname']),
              'name': decodeName(item['name']),
              'total': item['songnum'],
              'img': item['pic'],
              'desc': decodeName(item['intro']),
              'source': 'kw',
            },
          )
          .toList(),
      'limit': limit,
      'total': int.tryParse('${body['TOTAL']}') ?? 0,
      'source': 'kw',
    };
  }
}
