import '../../legacy_undefined.dart' show legacyProperty;
import '../../request.dart';
import '../base.dart';

class KwHotSearch extends HotSearchApi {
  @override
  Future<Map<String, dynamic>> getList([int retryNum = 0]) async {
    if (retryNum > 2) throw Exception('try max num');
    final requestObj = httpFetch(
      'http://hotword.kuwo.cn/hotword.s?prod=kwplayer_ar_9.3.0.1&corp=kuwo&newver=2&vipver=9.3.0.1&source=kwplayer_ar_9.3.0.1_40.apk&p2p=1&notrace=0&uid=0&plat=kwplayer_ar&rformat=json&encoding=utf8&tabid=1',
      RequestOptions(
        headers: {'User-Agent': 'Dalvik/2.1.0 (Linux; U; Android 9;)'},
      ),
    );
    final r = await requestObj.promise;
    if (r.statusCode != 200 || legacyProperty(r.body, 'status') != 'ok')
      throw Exception('获取热搜词失败');
    return {
      'source': 'kw',
      'list': (r.body['tagvalue'] as List)
          .map((item) => legacyProperty(item, 'key'))
          .toList(),
    };
  }
}
