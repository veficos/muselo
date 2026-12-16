import '../../request.dart';
import '../base.dart';
import 'util.dart';

class KgTipSearch extends TipSearchApi {
  @override
  Future<List<String>> search(String str) async {
    final body = await createHttpFetch(
      'https://searchtip.kugou.com/getSearchTip?MusicTipCount=10&keyword=${Uri.encodeComponent(str)}',
      RequestOptions(headers: {'referer': 'https://www.kugou.com/'}),
    );
    final records = (body is List ? body : body['info'] ?? body) as List;
    return (records[0]['RecordDatas'] as List)
        .map((info) => info['HintInfo'].toString())
        .toList();
  }
}
