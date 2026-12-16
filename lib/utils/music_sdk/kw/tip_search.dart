import '../../legacy_undefined.dart' show legacyProperty;
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../request.dart';
import '../base.dart';

class KwTipSearch extends TipSearchApi {
  RequestObj? _requestObj;

  Future<List> tipSearchBySong(String str) async {
    cancelTipSearch();
    _requestObj = httpFetch(
      'https://tips.kuwo.cn/t.s?corp=kuwo&newver=3&p2p=1&notrace=0&c=mbox&w=${Uri.encodeComponent(str)}&encoding=utf8&rformat=json',
    );
    final r = await _requestObj!.promise;
    if (r.statusCode != 200 ||
        !legacyTruthy(legacyProperty(r.body, 'WORDITEMS')))
      throw Exception('请求失败');
    return legacyProperty(r.body, 'WORDITEMS') as List;
  }

  void cancelTipSearch() => _requestObj?.cancelHttp();

  @override
  Future<List<dynamic>> search(String str) async => (await tipSearchBySong(
    str,
  )).map((item) => legacyProperty(item, 'RELWORD')).toList();
}
