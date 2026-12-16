import '../../legacy_undefined.dart' show legacyProperty;
import '../../request.dart';
import '../base.dart';

class MgHotSearch extends HotSearchApi {
  RequestObj? _requestObj;

  @override
  Future<Map<String, dynamic>> getList([int retryNum = 0]) async {
    _requestObj?.cancelHttp();
    if (retryNum > 2) throw Exception('try max num');

    final requestObj = httpFetch(
      'http://jadeite.migu.cn:7090/music_search/v3/search/hotword',
    );
    final resp = await requestObj.promise;
    final body = resp.body;
    if (resp.statusCode != 200 || legacyProperty(body, 'code') != '000000')
      throw Exception('获取热搜词失败');
    return {
      'source': 'mg',
      'list': filterList(
        legacyProperty(
          legacyProperty(
            legacyProperty(legacyProperty(body, 'data'), 'hotwords'),
            '0',
          ),
          'hotwordList',
        ),
      ),
    };
  }

  List<dynamic> filterList(dynamic rawList) {
    if (rawList is! List)
      throw ArgumentError('rawList.filter is not a function');
    return rawList
        .where((item) => legacyProperty(item, 'resourceType') == 'song')
        .map((item) => legacyProperty(item, 'word'))
        .toList();
  }
}

final hotSearch = MgHotSearch();
