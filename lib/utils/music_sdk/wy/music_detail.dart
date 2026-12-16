import '../../common.dart' show formatPlayTime, sizeFormate;
import '../../request.dart';
import 'response_values.dart';
import '../utils.dart' show formatSingerName;
import 'utils/crypto.dart';

/// 根据 privilege 生成 types/_types（musicDetail / songList / musicSearch 共用逻辑）
/// [useSq] 为 false 时 flac 的 size 恒为 null（songList.filterListDetail 的行为）
({List<Map<String, dynamic>> types, Map<String, dynamic> types_}) buildWyTypes(
  dynamic privilege,
  dynamic item, {
  bool useSq = true,
}) {
  final types = <Map<String, dynamic>>[];
  final types_ = <String, dynamic>{};
  String? size;

  String? sizeOf(String key) {
    final v = wyRead(item, key);
    return wyTruthy(v) ? sizeFormate(wyOutput(wyRead(v, 'size'))) : null;
  }

  if (wyEqual(wyRead(privilege, 'maxBrLevel'), 'hires')) {
    size = sizeOf('hr');
    types.add({'type': 'flac24bit', 'size': size});
    types_['flac24bit'] = {'size': size};
  }
  final maxbr = wyRead(privilege, 'maxbr');
  var level = -1;
  if (maxbr is num) {
    if (maxbr == 999000) {
      level = 3;
    } else if (maxbr == 320000) {
      level = 2;
    } else if (maxbr == 192000 || maxbr == 128000) {
      level = 1;
    }
  }
  if (level >= 3) {
    size = useSq ? sizeOf('sq') : null;
    types.add({'type': 'flac', 'size': size});
    types_['flac'] = {'size': size};
  }
  if (level >= 2) {
    size = sizeOf('h');
    types.add({'type': '320k', 'size': size});
    types_['320k'] = {'size': size};
  }
  if (level >= 1) {
    size = sizeOf('l');
    types.add({'type': '128k', 'size': size});
    types_['128k'] = {'size': size};
  }

  return (types: types.reversed.toList(), types_: types_);
}

List<Map<String, dynamic>> filterWySongs(
  dynamic songs,
  dynamic privileges, {
  bool playlist = false,
}) {
  final list = <Map<String, dynamic>>[];
  final rows = songs as List;
  for (var index = 0; index < rows.length; index++) {
    final item = rows[index];
    var privilege = wyRead(privileges, '$index');
    if (!wyStrict(wyRead(privilege, 'id'), wyRead(item, 'id'))) {
      privilege = (privileges as List).firstWhere(
        (p) => wyStrict(wyRead(p, 'id'), wyRead(item, 'id')),
        orElse: () => wyMissing,
      );
    }
    if (!wyTruthy(privilege)) continue;
    final t = buildWyTypes(privilege, item, useSq: !playlist);
    final pc = wyRead(item, 'pc');
    final private = wyTruthy(pc);
    final album = wyRead(item, 'al');
    final singer = private
        ? wyCoalesce(wyRead(pc, 'ar'), '')
        : playlist
        ? formatSingerName(wyOutput(wyRead(item, 'ar')), 'name')
        : wySinger(wyRead(item, 'ar'), optional: true);
    list.add({
      'singer': singer,
      'name': wyCoalesce(
        wyRead(private ? pc : item, private ? 'sn' : 'name'),
        '',
      ),
      'albumName': private
          ? wyCoalesce(wyRead(pc, 'alb'), '')
          : wyOptional(album, 'name'),
      'albumId': wyOptional(album, 'id'),
      'source': 'wy',
      'interval': formatPlayTime(wyNumber(wyRead(item, 'dt')) / 1000),
      'songmid': wyRead(item, 'id'),
      'img': private
          ? wyCoalesce(wyOptional(album, 'picUrl'), '')
          : wyOptional(album, 'picUrl'),
      'lrc': null,
      'otherSource': null,
      'types': t.types,
      '_types': t.types_,
      'typeUrl': <String, dynamic>{},
    });
  }
  return list;
}

class WyMusicDetail {
  List<Map<String, dynamic>> filterList(dynamic body) =>
      filterWySongs(wyRead(body, 'songs'), wyRead(body, 'privileges'));

  Future<Map<String, dynamic>> getList([
    List<dynamic> ids = const [],
    int retryNum = 0,
  ]) async {
    if (retryNum > 2) throw Exception('try max num');

    final requestObj = httpFetch(
      'https://music.163.com/weapi/v3/song/detail',
      RequestOptions(
        method: 'post',
        headers: {
          'User-Agent':
              'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/60.0.3112.90 Safari/537.36',
          'origin': 'https://music.163.com',
        },
        form: weapi({
          'c': '[${ids.map((id) => '{"id":${wyString(id)}}').join(',')}]',
          'ids': '[${wyJoin(ids)}]',
        }),
      ),
    );
    final resp = await requestObj.promise;
    final body = resp.body;
    if (resp.statusCode != 200 || wyRead(body, 'code') != 200) {
      throw Exception('获取歌曲详情失败');
    }
    return {'source': 'wy', 'list': filterList(body)};
  }
}

final musicDetailApi = WyMusicDetail();
