import '../../../config/legacy_values.dart' show legacyParseInt;
import '../../legacy_json.dart';
import '../../legacy_string.dart' show legacyString;

import '../../common.dart' show dateFormat, jsParseInt;
import '../../index.dart' show decodeName, formatPlayCount;
import '../../request.dart';
import '../base.dart';
import '../../legacy_undefined.dart';
import 'leaderboard.dart' show filterTxSongItem;
import 'utils/js_compat.dart';

String _formatPlayCount(dynamic n) => formatPlayCount(toNum(n) ?? 0);

class TxSongList extends SongListApi {
  RequestObj? _requestObjTags;
  RequestObj? _requestObjHotTags;
  RequestObj? _requestObjList;
  final limitList = 36;
  final limitSong = 100000;
  final successCode = 0;

  @override
  final List<Map<String, dynamic>> sortList = const [
    {'name': '推荐', 'tid': 'recommend', 'id': '-1'},
    {'name': '最热', 'tid': 'hot', 'id': '3'},
    {'name': '最新', 'tid': 'new', 'id': '2'},
  ];

  final regExpHotTagHtml = RegExp(
    r'class="c_bg_link js_tag_item" data-id="\w+">.+?<\/a>',
  );
  final regExpHotTag = RegExp(r'data-id="(\w+)">(.+?)<\/a>');
  final regExpListDetailLink = RegExp(r'\/playlist\/(\d+)');
  final regExpListDetailLink2 = RegExp(r'id=(\d+)');

  final tagsUrl =
      'https://u.y.qq.com/cgi-bin/musicu.fcg?loginUin=0&hostUin=0&format=json&inCharset=utf-8&outCharset=utf-8&notice=0&platform=wk_v15.json&needNewCode=0&data=%7B%22tags%22%3A%7B%22method%22%3A%22get_all_categories%22%2C%22param%22%3A%7B%22qq%22%3A%22%22%7D%2C%22module%22%3A%22playlist.PlaylistAllCategoriesServer%22%7D%7D';
  final hotTagUrl = 'https://c.y.qq.com/node/pc/wk_v15/category_playlist.html';

  String getListUrl(dynamic id, int page) {
    final intId = legacyParseInt(legacyString(id));
    return 'https://u.y.qq.com/cgi-bin/musicu.fcg?loginUin=0&hostUin=0&format=json&inCharset=utf-8&outCharset=utf-8&notice=0&platform=wk_v15.json&needNewCode=0&data=${Uri.encodeComponent(legacyJsonEncode({
      'comm': {'cv': 1602, 'ct': 20},
      'playlist': {
        'method': 'get_category_content',
        'param': {'titleid': intId, 'caller': '0', 'category_id': intId, 'size': limitList, 'page': page - 1, 'use_page': 1},
        'module': 'playlist.PlayListCategoryServer',
      },
    }))}';
  }

  String getListDetailUrl(dynamic id) {
    return 'https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg?type=1&json=1&utf8=1&onlysong=0&new_format=1&disstid=$id&loginUin=0&hostUin=0&format=json&inCharset=utf8&outCharset=utf-8&notice=0&platform=yqq.json&needNewCode=0';
  }

  Future<List<Map<String, dynamic>>> getTag([int tryNum = 0]) async {
    _requestObjTags?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    final obj = _requestObjTags = httpFetch(tagsUrl);
    final resp = await obj.promise;
    final body = resp.body;
    if (pick(body, ['code']) != successCode) return getTag(++tryNum);
    return filterTagInfo(body['tags']['data']['v_group']);
  }

  Future<List<Map<String, dynamic>>> getHotTag([int tryNum = 0]) async {
    _requestObjHotTags?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    final obj = _requestObjHotTags = httpFetch(hotTagUrl);
    final resp = await obj.promise;
    if (resp.statusCode != 200) return getHotTag(++tryNum);
    return filterInfoHotTag(
      resp.body is String ? resp.body as String : resp.rawBody,
    );
  }

  List<Map<String, dynamic>> filterInfoHotTag(String html) {
    final hotTags = <Map<String, dynamic>>[];
    for (final m in regExpHotTagHtml.allMatches(html)) {
      final result = regExpHotTag.firstMatch(m.group(0)!);
      if (result == null) continue;
      hotTags.add({
        'id': jsParseInt(result.group(1)),
        'name': result.group(2),
        'source': 'tx',
      });
    }
    return hotTags;
  }

  List<Map<String, dynamic>> filterTagInfo(dynamic rawList) {
    return (rawList as List)
        .map(
          (type) => <String, dynamic>{
            'name': type['group_name'],
            'list': (type['v_item'] as List)
                .map(
                  (item) => <String, dynamic>{
                    'parent_id': type['group_id'],
                    'parent_name': type['group_name'],
                    'id': item['id'],
                    'name': item['name'],
                    'source': 'tx',
                  },
                )
                .toList(),
          },
        )
        .toList();
  }

  Future<Map<String, dynamic>> getRecommendList(int page) async {
    final resp = await httpFetch(
      'https://u.y.qq.com/cgi-bin/musicu.fcg?loginUin=0&hostUin=0&format=json&inCharset=utf-8&outCharset=utf-8&notice=0&platform=wk_v15.json&needNewCode=0&data=${Uri.encodeComponent(legacyJsonEncode({
        'comm': {'cv': 1602, 'ct': 20},
        'playlist': {
          'module': 'music.playlist.PlaylistSquare',
          'method': 'GetRecommendWhole',
          'param': {
            'IsReqFeed': true,
            'FeedReq': {'From': (page - 1) * limitList, 'Size': limitList},
          },
        },
      }))}',
    ).promise;
    final body = resp.body;
    if (pick(body, ['code']) != successCode)
      throw Exception('tx getRecommendList failed');
    final feedRsp = body['playlist']['data']['FeedRsp'];
    final rawList = pick(feedRsp, ['List']);
    return {
      'list': rawList is List
          ? rawList.map((e) {
              final basic = e['Playlist']['basic'];
              return <String, dynamic>{
                'play_count': _formatPlayCount(basic['play_cnt']),
                'id': jsStr(basic['tid']),
                'author': decodeName(basic['creator']['nick']),
                'name': decodeName(basic['title']),
                'time': truthy(basic['modify_time'])
                    ? dateFormat(
                        (toNum(basic['modify_time']) ?? 0) * 1000,
                        'Y-M-D',
                      )
                    : '',
                'img': truthy(basic['cover']['medium_url'])
                    ? basic['cover']['medium_url']
                    : basic['cover']['default_url'],
                'total': basic['song_cnt'],
                'desc': decodeName(basic['desc']).replaceAll('<br>', '\n'),
                'source': 'tx',
              };
            }).toList()
          : <Map<String, dynamic>>[],
      'total': feedRsp['FromLimit'],
      'limit': limitList,
      'page': page,
      'source': 'tx',
    };
  }

  @override
  Future<Map<String, dynamic>> getList(
    String sortId,
    String tagId,
    int page, [
    int tryNum = 0,
  ]) async {
    _requestObjList?.cancelHttp();
    if (tryNum > 2) throw Exception('try max num');
    if (tagId.isEmpty) {
      if (looseEq(sortId, -1)) return getRecommendList(page);
      tagId = sortId;
    }
    final obj = _requestObjList = httpFetch(getListUrl(tagId, page));
    final resp = await obj.promise;
    final body = resp.body;
    if (pick(body, ['code']) != successCode)
      return getList(sortId, tagId, page, ++tryNum);
    return filterList(body['playlist']['data'], page);
  }

  Map<String, dynamic> filterList(dynamic data, int page) {
    final content = data['content'];
    return {
      'list': (content['v_item'] as List).map((e) {
        final basic = e['basic'];
        return <String, dynamic>{
          'play_count': _formatPlayCount(basic['play_cnt']),
          'id': jsStr(basic['tid']),
          'author': basic['creator']['nick'],
          'name': basic['title'],
          'img': truthy(basic['cover']['medium_url'])
              ? basic['cover']['medium_url']
              : basic['cover']['default_url'],
          'desc': decodeName(basic['desc']).replaceAll('<br>', '\n'),
          'source': 'tx',
        };
      }).toList(),
      'total': content['total_cnt'],
      'page': page,
      'limit': limitList,
      'source': 'tx',
    };
  }

  Future<String> handleParseId(String link, [int retryNum = 0]) async {
    if (retryNum > 2) throw Exception('link try max num');

    final requestObjListDetailLink = httpFetch(link);
    final resp = await requestObjListDetailLink.promise;
    if (resp.statusCode > 400) return handleParseId(link, ++retryNum);
    return resp.url;
  }

  Future<String> getListId(String id) async {
    if (RegExp(r'[?&:/]').hasMatch(id)) {
      if (!regExpListDetailLink.hasMatch(id)) {
        id = await handleParseId(id);
      }
      var result = regExpListDetailLink.firstMatch(id);
      if (result == null) {
        result = regExpListDetailLink2.firstMatch(id);
        if (result == null) throw Exception('failed');
      }
      id = result.group(1)!;
    }
    return id;
  }

  Future<Map<String, dynamic>> getListDetail2(
    String id, [
    int tryNum = 0,
  ]) async {
    if (tryNum > 2) throw Exception('try max num');

    final requestObjListDetail = httpFetch(
      'https://u.y.qq.com/cgi-bin/musicu.fcg',
      RequestOptions(
        method: 'post',
        headers: {
          'Origin': 'https://y.qq.com',
          'Referer': 'https://y.qq.com/n/yqq/playsquare/$id.html',
        },
        body: {
          'comm': {
            'cv': 4747474,
            'ct': 24,
            'format': 'json',
            'inCharset': 'utf-8',
            'outCharset': 'utf-8',
            'platform': 'yqq.json',
            'needNewCode': 1,
            'uin': 0,
          },
          'req_1': {
            'module': 'music.srfDissInfo.aiDissInfo',
            'method': 'uniform_get_Dissinfo',
            'param': {
              'disstid': jsParseInt(id),
              'userinfo': 1,
              'tag': 1,
              'orderlist': 1,
              'song_begin': 0,
              'song_num': limitSong,
              'onlysonglist': 0,
              'enc_host_uin': '',
            },
          },
        },
      ),
    );
    final resp = await requestObjListDetail.promise;
    final body = resp.body;
    if (pick(body, ['code']) != successCode)
      return getListDetail2(id, ++tryNum);
    if (pick(body, ['req_1', 'code']) != successCode) throw Exception('failed');

    final result = body['req_1']['data'];
    final dirinfo = result['dirinfo'];
    return {
      'list': filterListDetail(result['songlist']),
      'page': 1,
      'limit': limitSong,
      'total': result['total_song_num'],
      'source': 'tx',
      'info': {
        'name': dirinfo['title'],
        'img': dirinfo['picurl'],
        'desc': decodeName(dirinfo['desc'] ?? '').replaceAll('<br>', '\n'),
        'author': dirinfo['host_nick'],
        'play_count': _formatPlayCount(dirinfo['listennum']),
      },
    };
  }

  @override
  Future<Map<String, dynamic>> getListDetail(
    String id,
    int page, [
    int tryNum = 0,
  ]) => _getListDetail(id, page);

  Future<Map<String, dynamic>> _getListDetail(
    String id, [
    int tryNum = 0,
  ]) async {
    if (tryNum > 2) throw Exception('try max num');

    id = await getListId(id);

    final requestObjListDetail = httpFetch(
      getListDetailUrl(id),
      RequestOptions(
        headers: {
          'Origin': 'https://y.qq.com',
          'Referer': 'https://y.qq.com/n/yqq/playsquare/$id.html',
        },
      ),
    );
    final resp = await requestObjListDetail.promise;
    final body = resp.body;

    if (pick(body, ['code']) != successCode)
      return _getListDetail(id, ++tryNum);
    if (body['subcode'] != successCode || !truthy(body['cdlist']))
      return getListDetail2(id);
    final cdlist = body['cdlist'][0];
    final songlist = cdlist['songlist'] as List;
    return {
      'list': filterListDetail(songlist),
      'page': 1,
      'limit': songlist.length + 1,
      'total': songlist.length,
      'source': 'tx',
      'info': {
        'name': cdlist['dissname'],
        'img': cdlist['logo'],
        'desc': decodeName(cdlist['desc']).replaceAll('<br>', '\n'),
        'author': cdlist['nickname'],
        'play_count': _formatPlayCount(cdlist['visitnum']),
      },
    };
  }

  List<Map<String, dynamic>> filterListDetail(dynamic rawList) {
    return (rawList as List).map(filterTxSongItem).toList();
  }

  @override
  Future<Map<String, dynamic>> getTags([int tryNum = 0]) async {
    final r = await Future.wait([getTag(), getHotTag()], eagerError: true);
    return {'tags': r[0], 'hotTag': r[1], 'source': 'tx'};
  }

  @override
  Future<Map<String, dynamic>> search(
    String text,
    int page, [
    dynamic limit = 20,
    int retryNum = 0,
  ]) async {
    if (limit is LegacyUndefined) limit = 20;
    if (retryNum > 5) throw Exception('max retry');
    final resp = await httpFetch(
      'http://c.y.qq.com/soso/fcgi-bin/client_music_search_songlist?page_no=${page - 1}&num_per_page=$limit&format=json&query=${Uri.encodeComponent(text)}&remoteplace=txt.yqq.playlist&inCharset=utf8&outCharset=utf-8',
      RequestOptions(
        headers: {
          'User-Agent':
              'Mozilla/5.0 (compatible; MSIE 9.0; Windows NT 6.1; WOW64; Trident/5.0)',
          'Referer': 'http://y.qq.com/portal/search.html',
        },
      ),
    ).promise;
    final body = resp.body;
    if (!looseEq(pick(body, ['code']), 0))
      return search(text, page, limit, ++retryNum);
    return {
      'list': (body['data']['list'] as List).map((item) {
        return <String, dynamic>{
          'play_count': _formatPlayCount(item['listennum']),
          'id': jsStr(item['dissid']),
          'author': decodeName(item['creator']['name']),
          'name': decodeName(item['dissname']),
          'time': dateFormat(item['createtime'], 'Y-M-D'),
          'img': item['imgurl'],
          'total': item['song_count'],
          'desc': decodeName(
            decodeName(item['introduction']),
          ).replaceAll('<br>', '\n'),
          'source': 'tx',
        };
      }).toList(),
      'limit': limit,
      'total': body['data']['sum'],
      'source': 'tx',
    };
  }
}

final songList = TxSongList();
