import '../../request.dart';
import '../base.dart';
import '../utils.dart' show formatSingerName;
import 'response_values.dart';

final List<Map<String, dynamic>> boardList = [
  {'id': 'tx__4', 'name': '流行指数榜', 'bangid': '4'},
  {'id': 'tx__26', 'name': '热歌榜', 'bangid': '26'},
  {'id': 'tx__27', 'name': '新歌榜', 'bangid': '27'},
  {'id': 'tx__62', 'name': '飙升榜', 'bangid': '62'},
  {'id': 'tx__58', 'name': '说唱榜', 'bangid': '58'},
  {'id': 'tx__57', 'name': '喜力电音榜', 'bangid': '57'},
  {'id': 'tx__28', 'name': '网络歌曲榜', 'bangid': '28'},
  {'id': 'tx__5', 'name': '内地榜', 'bangid': '5'},
  {'id': 'tx__3', 'name': '欧美榜', 'bangid': '3'},
  {'id': 'tx__59', 'name': '香港地区榜', 'bangid': '59'},
  {'id': 'tx__16', 'name': '韩国榜', 'bangid': '16'},
  {'id': 'tx__60', 'name': '抖快榜', 'bangid': '60'},
  {'id': 'tx__29', 'name': '影视金曲榜', 'bangid': '29'},
  {'id': 'tx__17', 'name': '日本榜', 'bangid': '17'},
  {'id': 'tx__52', 'name': '腾讯音乐人原创榜', 'bangid': '52'},
  {'id': 'tx__36', 'name': 'K歌金曲榜', 'bangid': '36'},
  {'id': 'tx__61', 'name': '台湾地区榜', 'bangid': '61'},
  {'id': 'tx__63', 'name': 'DJ舞曲榜', 'bangid': '63'},
  {'id': 'tx__64', 'name': '综艺新歌榜', 'bangid': '64'},
  {'id': 'tx__65', 'name': '国风热歌榜', 'bangid': '65'},
  {'id': 'tx__67', 'name': '听歌识曲榜', 'bangid': '67'},
  {'id': 'tx__72', 'name': '动漫音乐榜', 'bangid': '72'},
  {'id': 'tx__73', 'name': '游戏音乐榜', 'bangid': '73'},
  {'id': 'tx__75', 'name': '有声榜', 'bangid': '75'},
  {'id': 'tx__131', 'name': '校园音乐人排行榜', 'bangid': '131'},
];

/// tx songList.filterListDetail 与 leaderboard.filterData 共用的歌曲格式化
Map<String, dynamic> filterTxSongItem(dynamic item) {
  final types = <Map<String, dynamic>>[];
  final types_ = <String, dynamic>{};
  final file = txRead(item, 'file');
  txAddFileTypes(file, types, types_, loose128: false);
  final album = txRead(item, 'album');
  final singers = txRead(item, 'singer');
  return {
    'singer': formatSingerName(txOutput(singers), 'name'),
    'name': txRead(item, 'title'),
    'albumName': txRead(album, 'name'),
    'albumId': txRead(album, 'mid'),
    'source': 'tx',
    'interval': txTime(txRead(item, 'interval')),
    'songId': txRead(item, 'id'),
    'albumMid': txRead(album, 'mid'),
    'strMediaMid': txRead(file, 'media_mid'),
    'songmid': txRead(item, 'mid'),
    'img': txCover(
      singers,
      txRead(album, 'mid'),
      txRead(album, 'name') == '' || txRead(album, 'name') == '空',
    ),
    'lrc': null,
    'otherSource': null,
    'types': types,
    '_types': types_,
    'typeUrl': <String, dynamic>{},
  };
}

class TxLeaderboard extends LeaderboardApi {
  final limit = 300;

  Future<HttpResponse> listDetailRequest(
    dynamic id,
    dynamic period,
    int limit,
  ) {
    return httpFetch(
      'https://u.y.qq.com/cgi-bin/musicu.fcg',
      RequestOptions(
        method: 'post',
        headers: {
          'User-Agent':
              'Mozilla/5.0 (compatible; MSIE 9.0; Windows NT 6.1; WOW64; Trident/5.0)',
        },
        body: {
          'toplist': {
            'module': 'musicToplist.ToplistInfoServer',
            'method': 'GetDetail',
            'param': {
              'topid': id,
              'num': limit,
              if (!identical(period, txMissing)) 'period': period,
            },
          },
          'comm': {'uin': 0, 'format': 'json', 'ct': 20, 'cv': 1859},
        },
      ),
    ).promise;
  }

  final regExpPeriodList = RegExp(
    r'<i class="play_cover__btn c_tx_link js_icon_play" data-listkey=".+?" data-listname=".+?" data-tid=".+?" data-date=".+?" .+?<\/i>',
  );
  final regExpPeriod = RegExp(
    r'data-listname="(.+?)" data-tid=".*?\/(.+?)" data-date="(.+?)" .+?<\/i>',
  );

  final Map<String, Map<String, dynamic>> periods = {};
  final periodUrl = 'https://c.y.qq.com/node/pc/wk_v15/top.html';

  Future<HttpResponse> getData(String url) {
    final requestDataObj = httpFetch(url);
    return requestDataObj.promise;
  }

  List<Map<String, dynamic>> filterData(dynamic rawList) {
    return (rawList as List).map(filterTxSongItem).toList();
  }

  Future<dynamic> getPeriods(dynamic bangid) async {
    final resp = await getData(periodUrl);
    final html = resp.body as String;
    final result = regExpPeriodList
        .allMatches(html)
        .map((m) => m.group(0)!)
        .toList();
    if (result.isEmpty) throw Exception('get data failed');
    for (final item in result) {
      final r = regExpPeriod.firstMatch(item);
      if (r == null) continue;
      periods[r.group(2)!] = {
        'name': r.group(1),
        'bangid': r.group(2),
        'period': r.group(3),
      };
    }
    final info = periods[txString(bangid)];
    return info == null ? txMissing : txRead(info, 'period');
  }

  @override
  Future<Map<String, dynamic>> getBoards([int retryNum = 0]) async {
    return {'list': boardList, 'source': 'tx'};
  }

  @override
  Future<Map<String, dynamic>> getList(
    dynamic bangid,
    int page, [
    int retryNum = 0,
  ]) async {
    if (++retryNum > 3) throw Exception('try max num');
    final id = txParseInt(bangid);
    final info = periods[txString(id)];
    final period = info != null ? txRead(info, 'period') : await getPeriods(id);
    final resp = await listDetailRequest(id, period, limit);
    final body = resp.body;
    if (txRead(body, 'code') != 0) return getList(id, page, retryNum);
    final songInfoList = txRead(
      txRead(txRead(body, 'toplist'), 'data'),
      'songInfoList',
    );
    return {
      'total': txOutput(txRead(songInfoList, 'length')),
      'list': filterData(songInfoList),
      'limit': limit,
      'page': 1,
      'source': 'tx',
    };
  }

}

final leaderboard = TxLeaderboard();
