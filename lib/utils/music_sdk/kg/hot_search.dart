import '../../index.dart' show decodeName;
import '../../legacy_undefined.dart' show legacyProperty;
import '../../request.dart';
import '../base.dart';

class KgHotSearch extends HotSearchApi {
  @override
  Future<Map<String, dynamic>> getList([int retryNum = 0]) async {
    if (retryNum > 2) throw Exception('try max num');
    final requestObj = httpFetch(
      'http://gateway.kugou.com/api/v3/search/hot_tab?signature=ee44edb9d7155821412d220bcaf509dd&appid=1005&clientver=10026&plat=0',
      RequestOptions(
        cache: null,
        headers: {
          'dfid': '1ssiv93oVqMp27cirf2CvoF1',
          'mid': '156798703528610303473757548878786007104',
          'clienttime': '1584257267',
          'x-router': 'msearch.kugou.com',
          'user-agent':
              'Android9-AndroidPhone-10020-130-0-searchrecommendprotocol-wifi',
          'kg-rc': '1',
        },
      ),
    );
    final r = await requestObj.promise;
    if (r.statusCode != 200 || legacyProperty(r.body, 'errcode') != 0)
      throw Exception('获取热搜词失败');
    final list = <String>[];
    for (final item in r.body['data']['list'] as List) {
      for (final k in item['keywords'] as List) {
        list.add(decodeName(k['keyword']));
      }
    }
    return {'source': 'kg', 'list': list};
  }
}
