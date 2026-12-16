import '../../legacy_error.dart';
import '../../legacy_string.dart';
import '../../legacy_undefined.dart' show legacyNullish;
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../legacy_date.dart';
import '../../index.dart' show decodeName, dateFormat2;
import '../../request.dart';
import '../base.dart';
import 'util.dart';
import '../utils.dart' show commentMaxPage;

dynamic _field(dynamic value, String key) {
  if (legacyNullish(value))
    throw StateError('Cannot read property $key of null');
  if (value is Map) return value[key];
  if (key == 'length' && value is String) return value.length;
  if (key == 'length' && value is List) return value.length;
  return null;
}

List<dynamic> _list(dynamic value) {
  if (value is! List) {
    throw StateError('Comment collection has no array method');
  }
  return value;
}

String _fieldString(dynamic value, String key) {
  final field = _field(value, key);
  return value is Map && value.containsKey(key)
      ? legacyString(field)
      : 'undefined';
}

String _decode(dynamic value) {
  if (!legacyTruthy(value)) return '';
  if (value is! String) throw StateError('Comment text has no replace method');
  return decodeName(value);
}

String _replaceAll(String raw, String search, String replacement) {
  return raw.replaceAllMapped(search, (match) {
    final out = StringBuffer();
    for (var i = 0; i < replacement.length; i++) {
      if (replacement[i] == r'$' && i + 1 < replacement.length) {
        final token = replacement[i + 1];
        if (token == r'$') {
          out.write(r'$');
          i++;
          continue;
        }
        if (token == '&') {
          out.write(search);
          i++;
          continue;
        }
        if (token == '`') {
          out.write(raw.substring(0, match.start));
          i++;
          continue;
        }
        if (token == "'") {
          out.write(raw.substring(match.end));
          i++;
          continue;
        }
      }
      out.write(replacement[i]);
    }
    return out.toString();
  });
}

const _ua =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/107.0.0.0 Safari/537.36 Edg/107.0.1418.24';

class KgComment extends CommentApi {
  String _params(String hash, int page, int limit) =>
      'dfid=0&mid=16249512204336365674023395779019&clienttime=${DateTime.now().millisecondsSinceEpoch}&uuid=0&extdata=$hash&appid=1005&code=fc4be23b4e972707f36b8a828a93ba8a&schash=$hash&clientver=11409&p=$page&clienttoken=&pagesize=$limit&ver=10&kugouid=0';

  Future<Map<String, dynamic>> _get(
    String type,
    Map<String, dynamic> musicInfo,
    int page,
    int limit,
    bool hot,
  ) async {
    final hash = _fieldString(musicInfo, 'hash');
    final params = _params(hash, page, limit);
    final obj = httpFetch(
      'http://m.comment.service.kugou.com/r/v1/rank/$type?$params&signature=${signatureParams(params)}',
      RequestOptions(cache: 'default', headers: {'User-Agent': _ua}),
    );
    final r = await obj.promise;
    if (r.statusCode != 200 || r.body is! Map || r.body['err_code'] != 0) {
      throw Exception(hot ? '获取热门评论失败' : '获取评论失败');
    }
    final total = r.body['count'] ?? 0;
    return {
      'source': 'kg',
      'comments': filterComment(
        legacyTruthy(r.body['list']) ? r.body['list'] : const [],
      ),
      'total': total,
      'page': page,
      'limit': limit,
      'maxPage': commentMaxPage(total, limit),
    };
  }

  @override
  Future<Map<String, dynamic>> getComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 20,
  ]) => _get('newest', musicInfo, page, limit, false);

  @override
  Future<Map<String, dynamic>> getHotComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 20,
  ]) => _get('topliked', musicInfo, page, limit, true);

  dynamic replaceAt(dynamic raw, dynamic atList) {
    for (final at in _list(atList)) {
      final search = '[at=${_fieldString(at, 'id')}]';
      final replacement = '@${_fieldString(at, 'name')} ';
      if (raw is! String) {
        throw StateError('Comment text has no replaceAll method');
      }
      raw = _replaceAll(raw, search, replacement);
    }
    return raw;
  }

  List<Map<String, dynamic>> filterComment(dynamic rawList) {
    if (rawList is Map && !rawList.containsKey('map')) {
      throw const LegacyError('undefined is not a function', name: 'TypeError');
    }
    return _list(rawList).map((item) {
      final atList = _field(item, 'atlist');
      final content = legacyTruthy(atList)
          ? replaceAt(_field(item, 'content'), atList)
          : _field(item, 'content');
      final addtime = legacyDateValue(
        item is Map && item.containsKey('addtime')
            ? _field(item, 'addtime')
            : legacyDateUndefined,
      );
      final data = <String, dynamic>{
        'id': _field(item, 'id'),
        'text': _decode(content),
        'images': legacyTruthy(_field(item, 'images'))
            ? _list(
                _field(item, 'images'),
              ).map((i) => _field(i, 'url')).toList()
            : [],
        'location': _field(item, 'location'),
        'time': _field(item, 'addtime'),
        'timeStr': dateFormat2(addtime),
        'userName': _field(item, 'user_name'),
        'avatar': _field(item, 'user_pic'),
        'userId': _field(item, 'user_id'),
        'likedCount': _field(_field(item, 'like'), 'likenum'),
        'replyNum': _field(item, 'reply_num'),
        'reply': [],
      };
      if (legacyTruthy(_field(item, 'pcontent'))) {
        return <String, dynamic>{
          'id': _field(item, 'id'),
          'text': _decode(_field(item, 'pcontent')),
          'time': null,
          'userName': _field(item, 'puser'),
          'avatar': null,
          'userId': _field(item, 'puser_id'),
          'likedCount': null,
          'replyNum': null,
          'reply': [data],
        };
      }
      return data;
    }).toList();
  }
}
