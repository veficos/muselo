import '../../legacy_error.dart';
import '../../legacy_string.dart';
import '../../legacy_date.dart';
import '../../../config/legacy_values.dart' show legacyParseInt;
import '../../index.dart' show dateFormat2;
import '../../request.dart';
import '../base.dart';
import 'song_id.dart';
import 'utils/index.dart';

const _ua =
    'Mozilla/5.0 (iPhone; CPU iPhone OS 13_2_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/13.0.3 Mobile/15E148 Safari/604.1';

const _missing = Object();

dynamic _field(dynamic value, String key, {Object? missing}) {
  if (value == null) throw StateError('Cannot read property $key of null');
  if (value is Map && !value.containsKey(key)) return missing;
  return jsGet(value, key);
}

List<dynamic> _list(dynamic value) {
  if (value is! List) throw StateError('Comment collection has no map method');
  return value;
}

double _timeOf(dynamic item, String key) => legacyDateValue(
  item is Map && item.containsKey(key) ? item[key] : legacyDateUndefined,
);

class MgComment extends CommentApi {
  final Map<String, dynamic> lastCommentIds = {};

  @override
  Future<Map<String, dynamic>> getComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 20,
  ]) async {
    if (!jsTruthy(musicInfo['songId'])) {
      final id = await getSongId(musicInfo);
      if (!jsTruthy(id)) throw Exception('获取评论失败');
      musicInfo['songId'] = id;
    }
    if (page == 1) lastCommentIds.clear();
    final lastCommentId = jsOr(lastCommentIds[page.toString()], '');
    if (!jsTruthy(lastCommentId) && page > 1) throw Exception('获取评论失败');
    final requestObj = httpFetch(
      'https://app.c.nf.migu.cn/MIGUM3.0/user/comment/stack/v1.0?pageSize=$limit&queryType=1&resourceId=${legacyString(musicInfo['songId'])}&resourceType=2&commentId=${legacyString(lastCommentId)}',
      RequestOptions(headers: {'User-Agent': _ua}),
    );
    final resp = await requestObj.promise;
    final body = resp.body;
    if (resp.statusCode != 200 || jsGet(body, 'code') != '000000')
      throw Exception('获取评论失败');
    final data = _field(body, 'data');
    final total = legacyParseInt(legacyString(_field(data, 'commentNums')));
    final list = filterComment(_field(data, 'comments', missing: _missing));
    lastCommentIds[(page + 1).toString()] = list.isNotEmpty
        ? list.last['id']
        : '';
    return {
      'source': 'mg',
      'comments': list,
      'total': total,
      'page': page,
      'limit': limit,
      'maxPage': _maxPage(total, limit),
    };
  }

  @override
  Future<Map<String, dynamic>> getHotComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 20,
  ]) async {
    if (!jsTruthy(musicInfo['songId'])) {
      final id = await getSongId(musicInfo);
      if (!jsTruthy(id)) throw Exception('获取评论失败');
      musicInfo['songId'] = id;
    }

    final requestObj2 = httpFetch(
      'https://app.c.nf.migu.cn/MIGUM3.0/user/comment/stack/v1.0?pageSize=$limit&queryType=2&resourceId=${legacyString(musicInfo['songId'])}&resourceType=2&hotCommentStart=${(page - 1) * limit}',
      RequestOptions(headers: {'User-Agent': _ua}),
    );
    final resp = await requestObj2.promise;
    final body = resp.body;
    if (resp.statusCode != 200 || jsGet(body, 'code') != '000000')
      throw Exception('获取热门评论失败');
    final data = _field(body, 'data');
    final total = legacyParseInt(legacyString(_field(data, 'cfgHotCount')));
    return {
      'source': 'mg',
      'comments': filterComment(_field(data, 'hotComments', missing: _missing)),
      'total': total,
      'page': page,
      'limit': limit,
      'maxPage': _maxPage(total, limit),
    };
  }

  num _maxPage(num total, int limit) {
    final m = (total / limit).ceilToDouble();
    return jsTruthy(m) ? m : 1;
  }

  dynamic _avatar(dynamic user) => jsOr(
    jsOr(_field(user, 'middleIcon'), _field(user, 'bigIcon')),
    _field(user, 'smallIcon'),
  );

  List<Map<String, dynamic>> filterComment(dynamic rawList) {
    if (identical(rawList, _missing)) {
      throw const LegacyError(
        "Cannot read property 'map' of undefined",
        name: 'TypeError',
      );
    }
    if (rawList == null) {
      throw const LegacyError(
        "Cannot read property 'map' of null",
        name: 'TypeError',
      );
    }
    if (identical(rawList, false)) {
      throw const LegacyError('undefined is not a function', name: 'TypeError');
    }
    if (rawList is Map &&
        rawList.containsKey('map') &&
        rawList['map'] == null) {
      throw const LegacyError('null is not a function', name: 'TypeError');
    }
    if (rawList is Map && !rawList.containsKey('map')) {
      throw const LegacyError('undefined is not a function', name: 'TypeError');
    }
    return _list(rawList).map((item) {
      final user = _field(item, 'user');
      return <String, dynamic>{
        'id': jsGet(item, 'commentId'),
        'text': jsGet(item, 'commentInfo'),
        'time': jsGet(item, 'commentTime'),
        'timeStr': dateFormat2(_timeOf(item, 'commentTime')),
        'userName': _field(user, 'nickName'),
        'avatar': _avatar(user),
        'userId': _field(user, 'userId'),
        'likedCount': _field(_field(item, 'opNumItem'), 'thumbNum'),
        'replyNum': jsGet(item, 'replyTotalCount'),
        'reply': _list(_field(item, 'replyComments')).map((c) {
          final u = _field(c, 'user');
          return <String, dynamic>{
            'id': jsGet(c, 'replyId'),
            'text': jsGet(c, 'replyInfo'),
            'time': jsGet(c, 'replyTime'),
            'timeStr': dateFormat2(_timeOf(c, 'replyTime')),
            'userName': _field(u, 'nickName'),
            'avatar': _avatar(u),
            'userId': _field(u, 'userId'),
            'likedCount': null,
            'replyNum': null,
          };
        }).toList(),
      };
    }).toList();
  }
}

final comment = MgComment();
