import '../../legacy_undefined.dart' show legacyProperty;
import '../../request.dart';
import '../base.dart';
import 'utils/index.dart';

class WyHotSearch extends HotSearchApi {
  RequestObj? _requestObj;

  @override
  Future<Map<String, dynamic>> getList([int retryNum = 0]) async {
    _requestObj?.cancelHttp();
    if (retryNum > 2) throw Exception('try max num');

    final requestObj = eapiRequest('/api/search/chart/detail', {
      'id': 'HOT_SEARCH_SONG#@#',
    });
    final resp = await requestObj.promise;
    final body = resp.body;
    if (resp.statusCode != 200 || legacyProperty(body, 'code') != 200)
      throw Exception('获取热搜词失败');

    return {'source': 'wy', 'list': filterList(body['data']['itemList'])};
  }

  List<dynamic> filterList(dynamic rawList) {
    return (rawList as List)
        .map((item) => legacyProperty(item, 'searchWord'))
        .toList();
  }
}

final hotSearch = WyHotSearch();
