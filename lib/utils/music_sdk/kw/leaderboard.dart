import 'dart:convert';

import '../../common.dart' show formatPlayTime;
import '../../index.dart' show decodeName;
import '../../request.dart';
import '../base.dart';
import '../../legacy_string.dart' show legacyJsonEqual;
import 'response_values.dart';
import 'util.dart';

final List<Map<String, dynamic>> _boardList =
    (jsonDecode(
              r'''[{"id": "kw__93", "name": "飙升榜", "bangid": "93"}, {"id": "kw__17", "name": "新歌榜", "bangid": "17"}, {"id": "kw__16", "name": "热歌榜", "bangid": "16"}, {"id": "kw__158", "name": "抖音热歌榜", "bangid": "158"}, {"id": "kw__292", "name": "铃声榜", "bangid": "292"}, {"id": "kw__284", "name": "热评榜", "bangid": "284"}, {"id": "kw__290", "name": "ACG新歌榜", "bangid": "290"}, {"id": "kw__286", "name": "台湾KKBOX榜", "bangid": "286"}, {"id": "kw__279", "name": "冬日暖心榜", "bangid": "279"}, {"id": "kw__281", "name": "巴士随身听榜", "bangid": "281"}, {"id": "kw__255", "name": "KTV点唱榜", "bangid": "255"}, {"id": "kw__280", "name": "家务进行曲榜", "bangid": "280"}, {"id": "kw__282", "name": "熬夜修仙榜", "bangid": "282"}, {"id": "kw__283", "name": "枕边轻音乐榜", "bangid": "283"}, {"id": "kw__278", "name": "古风音乐榜", "bangid": "278"}, {"id": "kw__264", "name": "Vlog音乐榜", "bangid": "264"}, {"id": "kw__242", "name": "电音榜", "bangid": "242"}, {"id": "kw__187", "name": "流行趋势榜", "bangid": "187"}, {"id": "kw__204", "name": "现场音乐榜", "bangid": "204"}, {"id": "kw__186", "name": "ACG神曲榜", "bangid": "186"}, {"id": "kw__185", "name": "最强翻唱榜", "bangid": "185"}, {"id": "kw__26", "name": "经典怀旧榜", "bangid": "26"}, {"id": "kw__104", "name": "华语榜", "bangid": "104"}, {"id": "kw__182", "name": "粤语榜", "bangid": "182"}, {"id": "kw__22", "name": "欧美榜", "bangid": "22"}, {"id": "kw__184", "name": "韩语榜", "bangid": "184"}, {"id": "kw__183", "name": "日语榜", "bangid": "183"}, {"id": "kw__145", "name": "会员畅听榜", "bangid": "145"}, {"id": "kw__153", "name": "网红新歌榜", "bangid": "153"}, {"id": "kw__64", "name": "影视金曲榜", "bangid": "64"}, {"id": "kw__176", "name": "DJ嗨歌榜", "bangid": "176"}, {"id": "kw__106", "name": "真声音", "bangid": "106"}, {"id": "kw__12", "name": "Billboard榜", "bangid": "12"}, {"id": "kw__49", "name": "iTunes音乐榜", "bangid": "49"}, {"id": "kw__180", "name": "beatport电音榜", "bangid": "180"}, {"id": "kw__13", "name": "英国UK榜", "bangid": "13"}, {"id": "kw__164", "name": "百大DJ榜", "bangid": "164"}, {"id": "kw__246", "name": "YouTube音乐排行榜", "bangid": "246"}, {"id": "kw__265", "name": "韩国Genie榜", "bangid": "265"}, {"id": "kw__14", "name": "韩国M-net榜", "bangid": "14"}, {"id": "kw__8", "name": "香港电台榜", "bangid": "8"}, {"id": "kw__15", "name": "日本公信榜", "bangid": "15"}, {"id": "kw__151", "name": "腾讯音乐人原创榜", "bangid": "151"}]''',
            )
            as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

List<Map<String, dynamic>> _sortQualityArray(List<Map<String, dynamic>> array) {
  const qualityMap = {'flac24bit': 4, 'flac': 3, '320k': 2, '128k': 1};
  final raw = <({int type, int index})>[];
  for (var i = 0; i < array.length; i++) {
    final t = qualityMap[array[i]['type']];
    if (t == null) continue;
    raw.add((type: t, index: i));
  }
  raw.sort((a, b) => a.type - b.type);
  return raw.map((r) => array[r.index]).toList();
}

class KwLeaderboard extends LeaderboardApi {
  final int limit = 100;

  List<Map<String, dynamic>> filterData(List rawList) {
    return rawList.map((item) {
      var types = <Map<String, dynamic>>[];
      final types0 = <String, dynamic>{};
      final qualitys = <String>{};
      for (final i in (kwRead(item, 'n_minfo') as String).split(';')) {
        final m = kwMInfoRxp.firstMatch(i);
        if (m == null) continue;
        final quality = m.group(2)!;
        final size = m.group(4)!.toUpperCase();
        if (!qualitys.add(quality)) continue;
        kwAddQualityType(types, types0, quality, size, size);
      }
      types = _sortQualityArray(types);
      return <String, dynamic>{
        'singer': formatSinger(decodeName(kwOutput(kwRead(item, 'artist')))),
        'name': decodeName(kwOutput(kwRead(item, 'name'))),
        'albumName': decodeName(kwOutput(kwRead(item, 'album'))),
        'albumId': kwOutput(kwRead(item, 'albumId')),
        'songmid': kwOutput(kwRead(item, 'id')),
        'source': 'kw',
        'interval': formatPlayTime(kwParseInt(kwRead(item, 'duration'))),
        'img': kwOutput(kwRead(item, 'pic')),
        'lrc': null,
        'otherSource': null,
        'types': types,
        '_types': types0,
        'typeUrl': <String, dynamic>{},
      };
    }).toList();
  }

  @override
  Future<Map<String, dynamic>> getBoards([int retryNum = 0]) async {
    return {'list': _boardList, 'source': 'kw'};
  }

  @override
  Future<Map<String, dynamic>> getList(
    dynamic id,
    int page, [
    int retryNum = 0,
  ]) async {
    if (++retryNum > 3) throw Exception('try max num');
    final requestBody = {
      'uid': '',
      'devId': '',
      'sFrom': 'kuwo_sdk',
      'user_type': 'AP',
      'carSource': 'kwplayercar_ar_6.0.1.0_apk_keluze.apk',
      'id': id,
      'pn': page - 1,
      'rn': limit,
    };
    final r = await httpFetch(
      'https://wbd.kuwo.cn/api/bd/bang/bang_info?${wbdCrypto.buildParam(requestBody)}',
      RequestOptions(cache: 'default'),
    ).promise;
    final rawData = wbdCrypto.decodeData(kwString(r.body));
    final data = kwRead(rawData, 'data');
    if (r.statusCode != 200 ||
        !legacyJsonEqual(kwOutput(kwRead(rawData, 'code')), 200) ||
        !kwTruthy(kwRead(data, 'musiclist'))) {
      return getList(id, page, retryNum);
    }
    final total = kwParseInt(kwRead(data, 'total'));
    return {
      'total': total,
      'list': filterData(kwRead(data, 'musiclist') as List),
      'limit': limit,
      'page': page,
      'source': 'kw',
    };
  }
}
