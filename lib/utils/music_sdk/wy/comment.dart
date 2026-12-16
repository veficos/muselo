import '../../legacy_error.dart';
import '../../legacy_string.dart';
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../index.dart' show dateFormat2;
import '../../request.dart';
import '../base.dart';
import '../tx/utils/js_compat.dart';
import 'utils/crypto.dart';
import '../utils.dart' show commentMaxPage;

const List<List<String>> _emojis = [
  ['大笑', '😃'],
  ['可爱', '😊'],
  ['憨笑', '☺️'],
  ['色', '😍'],
  ['亲亲', '😙'],
  ['惊恐', '😱'],
  ['流泪', '😭'],
  ['亲', '😚'],
  ['呆', '😳'],
  ['哀伤', '😔'],
  ['呲牙', '😁'],
  ['吐舌', '😝'],
  ['撇嘴', '😒'],
  ['怒', '😡'],
  ['奸笑', '😏'],
  ['汗', '😓'],
  ['痛苦', '😖'],
  ['惶恐', '😰'],
  ['生病', '😨'],
  ['口罩', '😷'],
  ['大哭', '😂'],
  ['晕', '😵'],
  ['发怒', '👿'],
  ['开心', '😄'],
  ['鬼脸', '😜'],
  ['皱眉', '😞'],
  ['流感', '😢'],
  ['爱心', '❤️'],
  ['心碎', '💔'],
  ['钟情', '💘'],
  ['星星', '⭐️'],
  ['生气', '💢'],
  ['便便', '💩'],
  ['强', '👍'],
  ['弱', '👎'],
  ['拜', '🙏'],
  ['牵手', '👫'],
  ['跳舞', '👯‍♀️'],
  ['禁止', '🙅‍♀️'],
  ['这边', '💁‍♀️'],
  ['爱意', '💏'],
  ['示爱', '👩‍❤️‍👨'],
  ['嘴唇', '👄'],
  ['狗', '🐶'],
  ['猫', '🐱'],
  ['猪', '🐷'],
  ['兔子', '🐰'],
  ['小鸡', '🐤'],
  ['公鸡', '🐔'],
  ['幽灵', '👻'],
  ['圣诞', '🎅'],
  ['外星', '👽'],
  ['钻石', '💎'],
  ['礼物', '🎁'],
  ['男孩', '👦'],
  ['女孩', '👧'],
  ['蛋糕', '🎂'],
  ['18', '🔞'],
  ['圈', '⭕'],
  ['叉', '❌'],
];

String _applyEmoji(String text) {
  for (final e in _emojis) {
    text = text.replaceAll('[${e[0]}]', e[1]);
  }
  return text;
}

const _missing = Object();

dynamic _field(dynamic value, String key, {Object? missing}) {
  if (value == null) throw StateError('Cannot read property $key of null');
  if (value is Map) return value.containsKey(key) ? value[key] : missing;
  if (key == '0') {
    if (value is List) return value.isEmpty ? missing : value.first;
    if (value is String) return value.isEmpty ? missing : value[0];
  }
  return missing;
}

dynamic _cached(Map<String, dynamic> data, String key) =>
    data.containsKey(key) ? data[key] : _missing;

String _content(dynamic value) {
  if (!legacyTruthy(value)) return '';
  if (value is! String)
    throw StateError('content.replaceAll is not a function');
  return _applyEmoji(value);
}

class _CursorTools {
  final Map<String, Map<String, dynamic>> cache = {};

  ({dynamic orderType, dynamic cursor, dynamic offset}) getCursor(
    String id,
    int page,
    int limit,
  ) {
    final cacheData = cache[id] ??= {};
    dynamic orderType = _missing;
    dynamic cursor = _missing;
    dynamic offset = _missing;
    if (page == 1) {
      cacheData['page'] = 1;
      cursor = cacheData['cursor'] = cacheData['prevCursor'] =
          DateTime.now().millisecondsSinceEpoch;
      orderType = 1;
      offset = 0;
    } else if (truthy(cacheData['page'])) {
      final cachePage = cacheData['page'] as int;
      cursor = _cached(cacheData, 'cursor');
      if (page > cachePage) {
        orderType = 1;
        offset = (page - cachePage - 1) * limit;
      } else if (page < cachePage) {
        orderType = 0;
        offset = (cachePage - page - 1) * limit;
      } else {
        cursor = cacheData['cursor'] = _cached(cacheData, 'prevCursor');
        offset = _cached(cacheData, 'offset');
        orderType = _cached(cacheData, 'orderType');
      }
    }
    return (orderType: orderType, cursor: cursor, offset: offset);
  }

  void setCursor(
    String id,
    dynamic cursor,
    dynamic orderType,
    dynamic offset,
    int page,
  ) {
    final cacheData = cache[id] ??= {};
    cacheData['prevCursor'] = _cached(cacheData, 'cursor');
    cacheData['cursor'] = cursor;
    cacheData['orderType'] = orderType;
    cacheData['offset'] = offset;
    cacheData['page'] = page;
  }
}

final _cursorTools = _CursorTools();

class WyComment extends CommentApi {

  @override
  Future<Map<String, dynamic>> getComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 20,
  ]) async {
    final songmid = legacyString(musicInfo['songmid']);

    final id = 'R_SO_4_$songmid';

    final cursorInfo = _cursorTools.getCursor(songmid, page, limit);

    final requestObj = httpFetch(
      'https://music.163.com/weapi/comment/resource/comments/get',
      RequestOptions(
        method: 'post',
        headers: {
          'User-Agent':
              'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/60.0.3112.90 Safari/537.36',
          'origin': 'https://music.163.com',
          'Refere': 'http://music.163.com/',
        },
        form: weapi({
          if (!identical(cursorInfo.cursor, _missing))
            'cursor': cursorInfo.cursor,
          if (!identical(cursorInfo.offset, _missing))
            'offset': cursorInfo.offset,
          if (!identical(cursorInfo.orderType, _missing))
            'orderType': cursorInfo.orderType,
          'pageNo': page,
          'pageSize': limit,
          'rid': id,
          'threadId': id,
        }),
      ),
    );
    final resp = await requestObj.promise;
    final body = resp.body;
    if (resp.statusCode != 200 || body is! Map || body['code'] != 200)
      throw Exception('获取评论失败');
    _cursorTools.setCursor(
      songmid,
      _field(body['data'], 'cursor', missing: _missing),
      cursorInfo.orderType,
      cursorInfo.offset,
      page,
    );
    return {
      'source': 'wy',
      'comments': filterComment(
        _field(body['data'], 'comments', missing: _missing),
      ),
      'total': _field(body['data'], 'totalCount'),
      'page': page,
      'limit': limit,
      'maxPage': commentMaxPage(_field(body['data'], 'totalCount'), limit),
    };
  }

  @override
  Future<Map<String, dynamic>> getHotComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 100,
  ]) async {
    final songmid = legacyString(musicInfo['songmid']);

    final id = 'R_SO_4_$songmid';

    final requestObj2 = httpFetch(
      'https://music.163.com/weapi/v1/resource/hotcomments/$id',
      RequestOptions(
        method: 'post',
        headers: {
          'User-Agent':
              'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/60.0.3112.90 Safari/537.36',
          'origin': 'https://music.163.com',
          'Refere': 'http://music.163.com/',
        },
        form: weapi({
          'rid': id,
          'limit': limit,
          'offset': limit * (page - 1),
          'beforeTime': DateTime.now().millisecondsSinceEpoch.toString(),
        }),
      ),
    );
    final resp = await requestObj2.promise;
    final body = resp.body;
    if (resp.statusCode != 200 || body is! Map || body['code'] != 200)
      throw Exception('获取热门评论失败');
    final total = body['total'] ?? 0;
    return {
      'source': 'wy',
      'comments': filterComment(_field(body, 'hotComments', missing: _missing)),
      'total': total,
      'page': page,
      'limit': limit,
      'maxPage': commentMaxPage(total, limit),
    };
  }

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
    if (rawList is Map && !rawList.containsKey('map')) {
      throw const LegacyError('undefined is not a function', name: 'TypeError');
    }
    if (rawList is! List) throw StateError('comments.map is not a function');
    return rawList.map((item) {
      final time = _field(item, 'time');
      final user = _field(item, 'user');
      final location = _field(item, 'ipLocation');
      final data = <String, dynamic>{
        'id': _field(item, 'commentId'),
        'text': _content(_field(item, 'content')),
        'time': legacyTruthy(time) ? time : '',
        'timeStr': legacyTruthy(time) ? dateFormat2(time) : '',
        'location': location == null ? null : _field(location, 'location'),
        'userName': _field(user, 'nickname'),
        'avatar': _field(user, 'avatarUrl'),
        'userId': _field(user, 'userId'),
        'likedCount': _field(item, 'likedCount'),
        'reply': <Map<String, dynamic>>[],
      };
      final beReplied = _field(item, 'beReplied');
      final replyData = legacyTruthy(beReplied)
          ? _field(beReplied, '0')
          : beReplied;
      if (!legacyTruthy(replyData)) return data;
      final replyUser = _field(replyData, 'user');
      final replyLocation = _field(replyData, 'ipLocation');
      return <String, dynamic>{
        'id': _field(item, 'commentId'),
        'rootId': _field(replyData, 'beRepliedCommentId'),
        'text': _content(_field(replyData, 'content')),
        'time': time,
        'timeStr': null,
        'location': replyLocation == null
            ? null
            : _field(replyLocation, 'location'),
        'userName': _field(replyUser, 'nickname'),
        'avatar': _field(replyUser, 'avatarUrl'),
        'userId': _field(replyUser, 'userId'),
        'likedCount': null,
        'reply': [data],
      };
    }).toList();
  }
}

final comment = WyComment();
