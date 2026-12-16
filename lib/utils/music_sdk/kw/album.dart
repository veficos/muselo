import '../../index.dart' show decodeName;
import '../../request.dart';
import 'js_compat.dart' show jsFormatPlayCount;
import 'util.dart';
import 'response_values.dart';

dynamic formatPlayCount(dynamic value) => jsFormatPlayCount(value);

class KwAlbum {
  final int limitSong = 1000;

  List<Map<String, dynamic>> filterListDetail(
    List rawList,
    String albumName,
    dynamic albumId,
  ) {
    return rawList.map((item) {
      final formats = (kwRead(item, 'formats') as String).split('|');
      final types = <Map<String, dynamic>>[];
      final types0 = <String, dynamic>{};
      void add(String fmt, String t) {
        if (!formats.contains(fmt)) return;
        types.add({'type': t, 'size': null});
        types0[t] = {'size': null};
      }

      add('MP3128', '128k');
      add('MP3H', '320k');
      add('ALFLAC', 'flac');
      add('HIRFLAC', 'flac24bit');
      return <String, dynamic>{
        'singer': formatSinger(decodeName(kwOutput(kwRead(item, 'artist')))),
        'name': decodeName(kwOutput(kwRead(item, 'name'))),
        'albumName': albumName,
        'albumId': albumId,
        'songmid': kwOutput(kwRead(item, 'id')),
        'source': 'kw',
        'interval': null,
        'img': kwOutput(kwRead(item, 'pic')),
        'lrc': null,
        'otherSource': null,
        'types': types,
        '_types': types0,
        'typeUrl': <String, dynamic>{},
      };
    }).toList();
  }

  Future<Map<String, dynamic>> getAlbumListDetail(
    String id,
    int page, [
    int retryNum = 0,
  ]) async {
    if (retryNum > 2) throw Exception('try max num');
    final r = await httpFetch(
      'http://search.kuwo.cn/r.s?pn=${page - 1}&rn=$limitSong&stype=albuminfo&albumid=$id&show_copyright_off=0&encoding=utf&vipver=MUSIC_9.1.0',
    ).promise;
    if (r.statusCode != 200) return getAlbumListDetail(id, page, retryNum + 1);
    final body = objStr2JSON(r.body as String);
    if (!kwTruthy(kwRead(body, 'musiclist'))) {
      return getAlbumListDetail(id, page, retryNum + 1);
    }
    final name = decodeName(kwOutput(kwRead(body, 'name')));
    return {
      'list': filterListDetail(
        body['musiclist'] as List,
        name,
        kwOutput(kwRead(body, 'albumid')),
      ),
      'page': page,
      'limit': limitSong,
      'total': kwParseInt(kwRead(body, 'songnum')),
      'source': 'kw',
      'info': {
        'name': name,
        'img': kwOutput(
          kwTruthy(kwRead(body, 'img'))
              ? kwRead(body, 'img')
              : kwRead(body, 'hts_img'),
        ),
        'desc': decodeName(kwOutput(kwRead(body, 'info'))),
        'author': decodeName(kwOutput(kwRead(body, 'artist'))),
      },
    };
  }
}

final album = KwAlbum();
