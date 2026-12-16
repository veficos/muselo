import '../../request.dart';
import '../../legacy_string.dart' show legacyString;
import '../base.dart';
import 'utils/crypto.dart';

CancelableResult<Map<String, dynamic>> getMusicInfo(dynamic songmid) {
  final id = legacyString(songmid);
  final requestObj = httpFetch(
    'https://music.163.com/weapi/v3/song/detail',
    RequestOptions(
      method: 'post',
      headers: {
        'User-Agent':
            'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/60.0.3112.90 Safari/537.36',
        'Referer': 'https://music.163.com/song?id=$id',
        'origin': 'https://music.163.com',
      },
      form: weapi({'c': '[{"id":$id}]', 'ids': '[$id]'}),
    ),
  );
  final promise = requestObj.promise.then((resp) {
    final body = resp.body;
    if (body is! Map ||
        body['code'] != 200 ||
        body['songs'] is! List ||
        (body['songs'] as List).isEmpty) {
      throw Exception('获取歌曲信息失败');
    }
    return Map<String, dynamic>.from(body['songs'][0] as Map);
  });
  return CancelableResult(promise, requestObj.cancelHttp);
}
