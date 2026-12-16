import '../../legacy_error.dart';
import '../../legacy_string.dart';
import '../../../config/legacy_values.dart';
import '../../index.dart' show dateFormat2;
import '../../request.dart';
import '../base.dart';
import '../utils.dart' show commentMaxPage;

class KwComment extends CommentApi {

  @override
  Future<Map<String, dynamic>> getComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 20,
  ]) async {
    final requestObj = httpFetch(
      'http://ncomment.kuwo.cn/com.s?f=web&type=get_comment&aapiver=1&prod=kwplayer_ar_10.5.2.0&digest=15&sid=${legacyString(musicInfo['songmid'])}&start=${limit * (page - 1)}&msgflag=1&count=$limit&newver=3&uid=0',
      RequestOptions(
        headers: {'User-Agent': 'Dalvik/2.1.0 (Linux; U; Android 9;)'},
      ),
    );
    final r = await requestObj.promise;
    if (r.statusCode != 200 ||
        r.body is! Map ||
        !legacyJsonEqual(r.body['code'], '200'))
      throw Exception('获取评论失败');
    final total = r.body['comments_counts'];
    return {
      'source': 'kw',
      'comments': filterComment(r.body['comments']),
      'total': total,
      'page': page,
      'limit': limit,
      'maxPage': commentMaxPage(total, limit),
    };
  }

  @override
  Future<Map<String, dynamic>> getHotComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 100,
  ]) async {
    final requestObj = httpFetch(
      'http://ncomment.kuwo.cn/com.s?f=web&type=get_rec_comment&aapiver=1&prod=kwplayer_ar_10.5.2.0&digest=15&sid=${legacyString(musicInfo['songmid'])}&start=${limit * (page - 1)}&msgflag=1&count=$limit&newver=3&uid=0',
      RequestOptions(
        headers: {'User-Agent': 'Dalvik/2.1.0 (Linux; U; Android 9;)'},
      ),
    );
    final r = await requestObj.promise;
    if (r.statusCode != 200 ||
        r.body is! Map ||
        !legacyJsonEqual(r.body['code'], '200'))
      throw Exception('获取热门评论失败');
    final total = r.body['hot_comments_counts'];
    return {
      'source': 'kw',
      'comments': filterComment(r.body['hot_comments']),
      'total': total,
      'page': page,
      'limit': limit,
      'maxPage': commentMaxPage(total, limit),
    };
  }

  String _decodePic(String value) {
    try {
      return legacyDecodeURIComponent(value);
    } on FormatException {
      throw const LegacyError('Malformed decodeURI input', name: 'URIError');
    }
  }

  List<Map<String, dynamic>> filterComment(dynamic rawList) {
    if (!legacyTruthy(rawList)) return [];
    if (rawList is Map &&
        rawList.containsKey('map') &&
        rawList['map'] == null) {
      throw const LegacyError('null is not a function', name: 'TypeError');
    }
    if (rawList is Map && !rawList.containsKey('map')) {
      throw const LegacyError('undefined is not a function', name: 'TypeError');
    }
    if (rawList is! List) throw StateError('comments.map is not a function');
    dynamic field(dynamic i, String name) {
      if (i == null) throw StateError('Cannot read properties of null');
      return i is Map ? i[name] : null;
    }

    Map<String, dynamic> item(dynamic i, {bool decodePic = false}) {
      final time = field(i, 'time');
      final timestamp = i is Map && i.containsKey('time')
          ? legacyJsonNumber(time) * 1000
          : double.nan;
      final pic = field(i, 'mpic');
      return {
        'id': field(i, 'id'),
        'text': field(i, 'msg'),
        'time': time,
        'timeStr': dateFormat2(timestamp),
        'userName': field(i, 'u_name'),
        'avatar': field(i, 'u_pic'),
        'userId': field(i, 'u_id'),
        'likedCount': field(i, 'like_num'),
        'images': legacyTruthy(pic)
            ? [decodePic ? _decodePic(legacyString(pic)) : pic]
            : [],
      };
    }

    return rawList.map((i) {
      final m = item(i, decodePic: true);
      final children = field(i, 'child_comments');
      if (legacyTruthy(children) && children is! List)
        throw StateError('child_comments.map is not a function');
      m['reply'] = legacyTruthy(children)
          ? (children as List).map((c) => item(c)).toList()
          : [];
      return m;
    }).toList();
  }
}
