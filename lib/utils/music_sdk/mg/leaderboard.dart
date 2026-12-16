import '../../legacy_undefined.dart' show legacyProperty;
import '../../request.dart';
import '../base.dart';
import 'music_info.dart';
import 'utils/index.dart';

const List<Map<String, dynamic>> boardList = [
  {'id': 'mg__27553319', 'name': '新歌榜', 'bangid': '27553319', 'source': 'mg'},
  {'id': 'mg__27186466', 'name': '热歌榜', 'bangid': '27186466', 'source': 'mg'},
  {'id': 'mg__27553408', 'name': '原创榜', 'bangid': '27553408', 'source': 'mg'},
  {'id': 'mg__75959118', 'name': '音乐风向榜', 'bangid': '75959118', 'source': 'mg'},
  {'id': 'mg__76557036', 'name': '彩铃分贝榜', 'bangid': '76557036', 'source': 'mg'},
  {'id': 'mg__76557745', 'name': '会员臻爱榜', 'bangid': '76557745', 'source': 'mg'},
  {'id': 'mg__23189800', 'name': '港台榜', 'bangid': '23189800', 'source': 'mg'},
  {'id': 'mg__23189399', 'name': '内地榜', 'bangid': '23189399', 'source': 'mg'},
  {'id': 'mg__19190036', 'name': '欧美榜', 'bangid': '19190036', 'source': 'mg'},
  {'id': 'mg__83176390', 'name': '国风金曲榜', 'bangid': '83176390', 'source': 'mg'},
];

class MgLeaderboard extends LeaderboardApi {
  int limit = 200;

  String getUrl(dynamic id, int page) {
    return 'https://app.c.nf.migu.cn/MIGUM2.0/v1.0/content/querycontentbyId.do?columnId=$id&needAll=0';
  }

  final successCode = '000000';

  Future<HttpResponse> getData(String url) {
    final requestObj = httpFetch(url);
    return requestObj.promise;
  }

  @override
  Future<Map<String, dynamic>> getBoards([int retryNum = 0]) async {
    return {
      'list': boardList.map((e) => <String, dynamic>{...e}).toList(),
      'source': 'mg',
    };
  }

  @override
  Future<Map<String, dynamic>> getList(
    dynamic bangid,
    int page, [
    int retryNum = 0,
  ]) {
    if (++retryNum > 3) return Future.error(Exception('try max num'));
    return getData(getUrl(bangid, page)).then((resp) {
      final body = resp.body;
      if (resp.statusCode != 200 || jsGet(body, 'code') != successCode)
        return getList(bangid, page, retryNum);
      final contents = legacyProperty(
        legacyProperty(body, 'columnInfo'),
        'contents',
      );
      if (contents is! List)
        throw ArgumentError('contents.map is not a function');
      final list = filterMusicInfoList(
        contents.map((m) => legacyProperty(m, 'objectInfo')).toList(),
      );
      return <String, dynamic>{
        'total': list.length,
        'list': list,
        'limit': limit,
        'page': page,
        'source': 'mg',
      };
    });
  }
}

final leaderboard = MgLeaderboard();
