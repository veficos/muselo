import '../../request.dart';
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../legacy_string.dart' show legacyString;
import '../../legacy_undefined.dart' show legacyProperty;

Future<String> getPic(Map<String, dynamic> songInfo) async {
  final songmid = '${songInfo['songmid']}';
  final r = await httpFetch(
    'http://media.store.kugou.com/v1/get_res_privilege',
    RequestOptions(
      method: 'POST',
      headers: {
        'KG-RC': '1',
        'KG-THash': 'expand_search_manager.cpp:852736169:451',
        'User-Agent': 'KuGou2012-9020-ExpandSearchManager',
      },
      body: {
        'appid': 1001,
        'area_code': '1',
        'behavior': 'play',
        'clientver': '9020',
        'need_hash_offset': 1,
        'relate': 1,
        'resource': [
          {
            'album_audio_id': songmid.length == 32
                ? '${songInfo['audioId']}'.split('_')[0]
                : songInfo['songmid'],
            'album_id': songInfo['albumId'],
            'hash': songInfo['hash'],
            'id': 0,
            'name': '${songInfo['singer']} - ${songInfo['name']}.mp3',
            'type': 'audio',
          },
        ],
        'token': '',
        'userid': 2626431536,
        'vip': 1,
      },
    ),
  ).promise;
  final body = r.body;
  if (body is! Map || body['error_code'] != 0) throw Exception('图片获取失败');
  final info = body['data'][0]['info'];
  final imgsize = info['imgsize'];
  final img = imgsize is List
      ? '${info['image']}'.replaceFirst(
          '{size}',
          legacyString(legacyProperty(imgsize, '0')),
        )
      : info['image'];
  if (!legacyTruthy(img)) throw Exception('Pic get failed');
  return '$img';
}
