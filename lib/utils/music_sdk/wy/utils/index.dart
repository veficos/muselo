import '../../../request.dart';
import 'crypto.dart';

RequestObj eapiRequest(Object? url, Object? data, [String? cookie]) {
  final headers = <String, String>{
    'User-Agent':
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/60.0.3112.90 Safari/537.36',
    'origin': 'https://music.163.com',
  };
  if (cookie != null && cookie.isNotEmpty) headers['cookie'] = cookie;
  return httpFetch(
    'http://interface.music.163.com/eapi/batch',
    RequestOptions(
      method: 'post',
      headers: headers,
      cache: 'default',
      form: eapi(url, data),
    ),
  );
}
