import '../../index.dart' show decodeName;
import '../../legacy_string.dart' show legacyFormEncode;
import '../../request.dart';
import '../base.dart';
import 'music_search.dart';

/// 酷我歌手：search.kuwo.cn 的歌手搜索与 artist2music（参考 listen1 kuwo.js 注释掉的旧接口）。
/// 带上客户端参数时接口返回标准 JSON，否则是单引号的 JS 字面量。
class KwSinger extends SingerApi {
  static const _client =
      'client=kt&uid=794762570&ver=kwplayer_ar_9.2.2.1&vipver=1&show_copyright_off=1&newver=1&cluster=0&strategy=2012&encoding=utf8&rformat=json&vermerge=1&mobi=1';

  @override
  Future<Map<String, dynamic>?> find(String name) async {
    final body = (await httpFetch('http://search.kuwo.cn/r.s?$_client&${legacyFormEncode({'all': name})}&pn=0&rn=10&ft=artist').promise).body;
    if (body is! Map) return null;
    final base = body['BASEPICPATH']?.toString() ?? 'http://img1.kuwo.cn/star/starheads/';
    final list = body['abslist'] is List ? body['abslist'] as List : const [];
    return pickSinger(name, [
      for (final a in list.whereType<Map>())
        {
          'id': a['ARTISTID']?.toString() ?? '',
          'name': decodeName(a['ARTIST']?.toString() ?? ''),
          'img': (a['PICPATH']?.toString() ?? '').isEmpty ? null : '$base${a['PICPATH']}',
        },
    ]);
  }

  @override
  Future<Map<String, dynamic>> getSongs(String singerId, int page) async {
    final body = (await httpFetch(
      'http://search.kuwo.cn/r.s?$_client&stype=artist2music&sortby=0&alflac=1&pcmp4=1&artistid=$singerId&pn=${page - 1}&rn=$limit',
    ).promise)
        .body;
    if (body is! Map || body['musiclist'] is! List) throw Exception('kw singer songs failed');
    // artist2music 的字段是小写的，换成歌曲搜索的大写字段后交给搜索的解析。没有音质信息的歌曲跳过。
    final raw = [
      for (final m in (body['musiclist'] as List).whereType<Map>())
        if ((m['N_MINFO']?.toString() ?? '').isNotEmpty)
          {
            'MUSICRID': m['musicrid']?.toString() ?? '',
            'SONGNAME': m['name'] ?? '',
            'ARTIST': m['artist'] ?? '',
            'ALBUM': m['album'] ?? '',
            'ALBUMID': m['albumid'] ?? '',
            'DURATION': m['duration'] ?? '0',
            'N_MINFO': m['N_MINFO'],
          },
    ];
    return {
      'list': KwMusicSearch().handleResult(raw) ?? const <Map<String, dynamic>>[],
      'total': int.tryParse(body['total']?.toString() ?? '') ?? raw.length,
    };
  }
}
