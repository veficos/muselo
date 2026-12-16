import 'dart:convert';

import '../../legacy_string.dart' show legacyJsonEqual;
import 'response_values.dart';
import '../../index.dart' show decodeName;
import '../../request.dart';
import '../base.dart';
import '../utils.dart' show formatSingerName;

final List<Map<String, dynamic>> _boardList =
    (jsonDecode(
              r'''[{"id": "kg__8888", "name": "TOP500", "bangid": "8888"}, {"id": "kg__6666", "name": "飙升榜", "bangid": "6666"}, {"id": "kg__59703", "name": "蜂鸟流行音乐榜", "bangid": "59703"}, {"id": "kg__52144", "name": "抖音热歌榜", "bangid": "52144"}, {"id": "kg__52767", "name": "快手热歌榜", "bangid": "52767"}, {"id": "kg__24971", "name": "DJ热歌榜", "bangid": "24971"}, {"id": "kg__23784", "name": "网络红歌榜", "bangid": "23784"}, {"id": "kg__44412", "name": "说唱先锋榜", "bangid": "44412"}, {"id": "kg__31308", "name": "内地榜", "bangid": "31308"}, {"id": "kg__33160", "name": "电音榜", "bangid": "33160"}, {"id": "kg__31313", "name": "香港地区榜", "bangid": "31313"}, {"id": "kg__51341", "name": "民谣榜", "bangid": "51341"}, {"id": "kg__54848", "name": "台湾地区榜", "bangid": "54848"}, {"id": "kg__31310", "name": "欧美榜", "bangid": "31310"}, {"id": "kg__33162", "name": "ACG新歌榜", "bangid": "33162"}, {"id": "kg__31311", "name": "韩国榜", "bangid": "31311"}, {"id": "kg__31312", "name": "日本榜", "bangid": "31312"}, {"id": "kg__49225", "name": "80后热歌榜", "bangid": "49225"}, {"id": "kg__49223", "name": "90后热歌榜", "bangid": "49223"}, {"id": "kg__49224", "name": "00后热歌榜", "bangid": "49224"}, {"id": "kg__33165", "name": "粤语金曲榜", "bangid": "33165"}, {"id": "kg__33166", "name": "欧美金曲榜", "bangid": "33166"}, {"id": "kg__33163", "name": "影视金曲榜", "bangid": "33163"}, {"id": "kg__51340", "name": "伤感榜", "bangid": "51340"}, {"id": "kg__35811", "name": "会员专享榜", "bangid": "35811"}, {"id": "kg__37361", "name": "雷达榜", "bangid": "37361"}, {"id": "kg__21101", "name": "分享榜", "bangid": "21101"}, {"id": "kg__46910", "name": "综艺新歌榜", "bangid": "46910"}, {"id": "kg__30972", "name": "酷狗音乐人原创榜", "bangid": "30972"}, {"id": "kg__60170", "name": "闽南语榜", "bangid": "60170"}, {"id": "kg__65234", "name": "儿歌榜", "bangid": "65234"}, {"id": "kg__4681", "name": "美国BillBoard榜", "bangid": "4681"}, {"id": "kg__25028", "name": "Beatport电子舞曲榜", "bangid": "25028"}, {"id": "kg__4680", "name": "英国单曲榜", "bangid": "4680"}, {"id": "kg__38623", "name": "韩国Melon音乐榜", "bangid": "38623"}, {"id": "kg__42807", "name": "joox本地热歌榜", "bangid": "42807"}, {"id": "kg__36107", "name": "小语种热歌榜", "bangid": "36107"}, {"id": "kg__4673", "name": "日本公信榜", "bangid": "4673"}, {"id": "kg__46868", "name": "日本SPACE SHOWER榜", "bangid": "46868"}, {"id": "kg__42808", "name": "KKBOX风云榜", "bangid": "42808"}, {"id": "kg__60171", "name": "越南语榜", "bangid": "60171"}, {"id": "kg__60172", "name": "泰语榜", "bangid": "60172"}, {"id": "kg__59895", "name": "R&B榜", "bangid": "59895"}, {"id": "kg__59896", "name": "摇滚榜", "bangid": "59896"}, {"id": "kg__59897", "name": "爵士榜", "bangid": "59897"}, {"id": "kg__59898", "name": "乡村音乐榜", "bangid": "59898"}, {"id": "kg__59900", "name": "纯音乐榜", "bangid": "59900"}, {"id": "kg__59899", "name": "古典榜", "bangid": "59899"}, {"id": "kg__22603", "name": "5sing音乐榜", "bangid": "22603"}, {"id": "kg__21335", "name": "繁星音乐榜", "bangid": "21335"}, {"id": "kg__33161", "name": "古风新歌榜", "bangid": "33161"}]''',
            )
            as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

class KgLeaderboard extends LeaderboardApi {
  final int listDetailLimit = 100;

  String getUrl(int p, dynamic id, int limit) =>
      'http://mobilecdnbj.kugou.com/api/v3/rank/song?version=9108&ranktype=1&plat=0&pagesize=$limit&area_code=1&page=$p&rankid=${kgString(id)}&with_res_tag=0&show_portrait_mv=1';

  List<Map<String, dynamic>> filterData(dynamic rawList) {
    return (rawList as List).map((item) {
      final types = <Map<String, dynamic>>[];
      final types0 = <String, dynamic>{};
      void add(String sizeKey, String hashKey, String type) {
        final s = kgRead(item, sizeKey);
        if (s is num && s == 0) return;
        final size = kgSize(s);
        types.add({'type': type, 'size': size, 'hash': kgRead(item, hashKey)});
        types0[type] = {'size': size, 'hash': kgRead(item, hashKey)};
      }

      add('filesize', 'hash', '128k');
      add('320filesize', '320hash', '320k');
      add('sqfilesize', 'sqhash', 'flac');
      add('filesize_high', 'hash_high', 'flac24bit');
      return <String, dynamic>{
        'singer': formatSingerName(
          kgOutput(kgRead(item, 'authors')),
          'author_name',
        ),
        'name': decodeName(kgOutput(kgRead(item, 'songname'))),
        'albumName': decodeName(kgOutput(kgRead(item, 'remark'))),
        'albumId': kgRead(item, 'album_id'),
        'songmid': kgRead(item, 'audio_id'),
        'source': 'kg',
        'interval': kgTime(kgRead(item, 'duration')),
        'img': null,
        'lrc': null,
        'hash': kgRead(item, 'hash'),
        'otherSource': null,
        'types': types,
        '_types': types0,
        'typeUrl': <String, dynamic>{},
      };
    }).toList();
  }

  @override
  Future<Map<String, dynamic>> getBoards([int retryNum = 0]) async {
    return {'list': _boardList, 'source': 'kg'};
  }

  @override
  Future<Map<String, dynamic>> getList(
    dynamic bangid,
    int page, [
    int retryNum = 0,
  ]) async {
    if (++retryNum > 3) throw Exception('try max num');
    final body = (await httpFetch(
      getUrl(page, bangid, listDetailLimit),
    ).promise).body;
    if (!legacyJsonEqual(kgOutput(kgRead(body, 'errcode')), 0)) {
      return getList(bangid, page, retryNum);
    }
    final data = kgRead(body, 'data');
    return {
      'total': kgOutput(kgRead(data, 'total')),
      'list': filterData(kgRead(data, 'info')),
      'limit': 100,
      'page': page,
      'source': 'kg',
    };
  }
}
