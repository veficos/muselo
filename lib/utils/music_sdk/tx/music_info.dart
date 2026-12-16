import '../../request.dart';
import 'response_values.dart';

String _getSinger(dynamic singers) {
  if (singers is! List) {
    throw ArgumentError('singers.forEach is not a function');
  }
  final names = singers.map((singer) => txRead(singer, 'name')).toList();
  return names.map((name) => txNullish(name) ? '' : txString(name)).join('、');
}

/// 未传 songmid（JS 中的 undefined）时请求参数省略 song_mid。
const _missingSongMid = Object();

/// 返回 null 表示无可播放文件（file.media_mid 为空）。
Future<Map<String, dynamic>?> getMusicInfo([
  dynamic songmid = _missingSongMid,
]) {
  final requestObj = httpFetch(
    'https://u.y.qq.com/cgi-bin/musicu.fcg',
    RequestOptions(
      method: 'post',
      headers: {
        'User-Agent':
            'Mozilla/5.0 (compatible; MSIE 9.0; Windows NT 6.1; WOW64; Trident/5.0)',
      },
      body: {
        'comm': {'ct': '19', 'cv': '1859', 'uin': '0'},
        'req': {
          'module': 'music.pf_song_detail_svr',
          'method': 'get_song_detail_yqq',
          'param': {
            'song_type': 0,
            if (!identical(songmid, _missingSongMid)) 'song_mid': songmid,
          },
        },
      },
    ),
  );
  return requestObj.promise.then((resp) {
    final body = resp.body;
    if (!txEqual(txRead(body, 'code'), 0) ||
        !txEqual(txRead(txRead(body, 'req'), 'code'), 0)) {
      throw Exception('获取歌曲信息失败');
    }
    final item = txRead(txRead(txRead(body, 'req'), 'data'), 'track_info');
    if (!txTruthy(txOptional(txRead(item, 'file'), 'media_mid'))) return null;

    final types = <Map<String, dynamic>>[];
    final types_ = <String, dynamic>{};
    final file = txRead(item, 'file');
    txAddFileTypes(file, types, types_, loose128: true);
    dynamic albumId = '';
    dynamic albumName = '';
    if (txTruthy(txRead(item, 'album'))) {
      albumName = txRead(txRead(item, 'album'), 'name');
      albumId = txRead(txRead(item, 'album'), 'mid');
    }
    final singers = txRead(item, 'singer');
    return <String, dynamic>{
      'singer': _getSinger(singers),
      'name': txRead(item, 'title'),
      'albumName': albumName,
      'albumId': albumId,
      'source': 'tx',
      'interval': txTime(txRead(item, 'interval')),
      'songId': txRead(item, 'id'),
      'albumMid': txNullish(txOptional(txRead(item, 'album'), 'mid'))
          ? ''
          : txRead(txRead(item, 'album'), 'mid'),
      'strMediaMid': txRead(file, 'media_mid'),
      'songmid': txRead(item, 'mid'),
      'img': txCover(singers, albumId, albumId == '' || albumId == '空'),
      'types': types,
      '_types': types_,
      'typeUrl': <String, dynamic>{},
    };
  });
}
