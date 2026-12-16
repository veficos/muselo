import '../../legacy_undefined.dart' show legacyProperty;
import '../../request.dart';
import '../base.dart';

class TxHotSearch extends HotSearchApi {
  RequestObj? _requestObj;

  @override
  Future<Map<String, dynamic>> getList([int retryNum = 0]) async {
    _requestObj?.cancelHttp();
    if (retryNum > 2) throw Exception('try max num');

    final requestObj = httpFetch(
      'https://u.y.qq.com/cgi-bin/musicu.fcg',
      RequestOptions(
        method: 'post',
        body: {
          'comm': {
            'ct': '19',
            'cv': '1803',
            'guid': '0',
            'patch': '118',
            'psrf_access_token_expiresAt': 0,
            'psrf_qqaccess_token': '',
            'psrf_qqopenid': '',
            'psrf_qqunionid': '',
            'tmeAppID': 'qqmusic',
            'tmeLoginType': 0,
            'uin': '0',
            'wid': '0',
          },
          'hotkey': {
            'method': 'GetHotkeyForQQMusicPC',
            'module': 'tencent_musicsoso_hotkey.HotkeyService',
            'param': {'search_id': '', 'uin': 0},
          },
        },
        headers: {'Referer': 'https://y.qq.com/portal/player.html'},
      ),
    );
    final resp = await requestObj.promise;
    final body = resp.body;
    if (resp.statusCode != 200 || legacyProperty(body, 'code') != 0)
      throw Exception('获取热搜词失败');
    return {
      'source': 'tx',
      'list': filterList(body['hotkey']['data']['vec_hotkey']),
    };
  }

  List<dynamic> filterList(dynamic rawList) {
    return (rawList as List)
        .map((item) => legacyProperty(item, 'query'))
        .toList();
  }
}

final hotSearch = TxHotSearch();
