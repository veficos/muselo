import '../../../legacy_json.dart';
import '../../../request.dart';
import 'crypto.dart';

Future<HttpResponse> signRequest(Map<String, dynamic> data) async {
  final sign = await zzcSign(legacyJsonEncode(data));
  return httpFetch(
    'https://u.y.qq.com/cgi-bin/musics.fcg?sign=$sign',
    RequestOptions(
      method: 'post',
      headers: {'User-Agent': 'QQMusic 14090508(android 12)'},
      body: data,
    ),
  ).promise;
}
