import 'dart:collection';
import '../../../config/legacy_values.dart' show legacyTruthy, legacyParseInt;
import '../../legacy_string.dart';
import '../../legacy_error.dart';
import '../../index.dart' show dateFormat2;
import '../../request.dart';
import '../base.dart';
import 'music_info.dart';
import 'utils/js_compat.dart';
import '../utils.dart' show commentMaxPage;

const Map<String, String> _emojis = {
  'e400846': '😘',
  'e400874': '😴',
  'e400825': '😃',
  'e400847': '😙',
  'e400835': '😍',
  'e400873': '😳',
  'e400836': '😎',
  'e400867': '😭',
  'e400832': '😊',
  'e400837': '😏',
  'e400875': '😫',
  'e400831': '😉',
  'e400855': '😡',
  'e400823': '😄',
  'e400862': '😨',
  'e400844': '😖',
  'e400841': '😓',
  'e400830': '😈',
  'e400828': '😆',
  'e400833': '😋',
  'e400822': '😀',
  'e400843': '😕',
  'e400829': '😇',
  'e400824': '😂',
  'e400834': '😌',
  'e400877': '😷',
  'e400132': '🍉',
  'e400181': '🍺',
  'e401067': '☕️',
  'e400186': '🥧',
  'e400343': '🐷',
  'e400116': '🌹',
  'e400126': '🍃',
  'e400613': '💋',
  'e401236': '❤️',
  'e400622': '💔',
  'e400637': '💣',
  'e400643': '💩',
  'e400773': '🔪',
  'e400102': '🌛',
  'e401328': '🌞',
  'e400420': '👏',
  'e400914': '🙌',
  'e400408': '👍',
  'e400414': '👎',
  'e401121': '✋',
  'e400396': '👋',
  'e400384': '👉',
  'e401115': '✊',
  'e400402': '👌',
  'e400905': '🙈',
  'e400906': '🙉',
  'e400907': '🙊',
  'e400562': '👻',
  'e400932': '🙏',
  'e400644': '💪',
  'e400611': '💉',
  'e400185': '🎁',
  'e400655': '💰',
  'e400325': '🐥',
  'e400612': '💊',
  'e400198': '🎉',
  'e401685': '⚡️',
  'e400631': '💝',
  'e400768': '🔥',
  'e400432': '👑',
};

const _missing = Object();
final _songIdMap = HashMap<dynamic, dynamic>(
  equals: (a, b) => a == b || a is num && b is num && a.isNaN && b.isNaN,
  hashCode: (value) => value is num && value.isNaN ? 0 : value.hashCode,
);

dynamic _field(dynamic value, String key, {Object? missing}) {
  if (value == null) throw StateError('Cannot read property $key of null');
  if (value is Map) return value.containsKey(key) ? value[key] : missing;
  if (key == '0' && value is List) return value.isEmpty ? missing : value.first;
  if (key == '0' && value is String) return value.isEmpty ? missing : value[0];
  return missing;
}

String _string(dynamic value) =>
    identical(value, _missing) ? 'undefined' : legacyString(value);
String _id(dynamic value, String key) =>
    _string(_field(value, key, missing: _missing));

void _assign(dynamic value, String key, dynamic entry) {
  if (value is Map) {
    value[key] = entry;
    return;
  }
  if (value is List) return;
  throw StateError('Cannot assign property $key');
}

class TxComment extends CommentApi {
  Future<dynamic> getSongId(Map<String, dynamic> mInfo) async {
    final songId = mInfo['songId'];
    if (legacyTruthy(songId)) return songId;
    final songmid = mInfo.containsKey('songmid') ? mInfo['songmid'] : _missing;
    if (_songIdMap.containsKey(songmid)) return _songIdMap[songmid];
    final info = await (identical(songmid, _missing)
        ? getMusicInfo()
        : getMusicInfo(songmid));
    if (info == null) throw StateError('Cannot read songId of null');
    final resolved = info.containsKey('songId') ? info['songId'] : _missing;
    _songIdMap[songmid] = resolved;
    return resolved;
  }


  @override
  Future<Map<String, dynamic>> getComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 20,
  ]) async {
    final songId = await getSongId(musicInfo);

    final requestObj = httpFetch(
      'http://c.y.qq.com/base/fcgi-bin/fcg_global_comment_h5.fcg',
      RequestOptions(
        method: 'POST',
        headers: {
          'User-Agent':
              'Mozilla/5.0 (compatible; MSIE 9.0; Windows NT 6.1; WOW64; Trident/5.0)',
        },
        form: {
          'uin': '0',
          'format': 'json',
          'cid': '205360772',
          'reqtype': '2',
          'biztype': '1',
          'topid': identical(songId, _missing) ? 'undefined' : songId,
          'cmd': '8',
          'needmusiccrit': '1',
          'pagenum': page - 1,
          'pagesize': limit,
        },
      ),
    );
    final resp = await requestObj.promise;
    final body = resp.body;
    if (resp.statusCode != 200 || pick(body, ['code']) != 0)
      throw Exception('获取评论失败');
    final comment = body['comment'];
    return {
      'source': 'tx',
      'comments': filterNewComment(
        _field(comment, 'commentlist', missing: _missing),
      ),
      'total': _field(comment, 'commenttotal'),
      'page': page,
      'limit': limit,
      'maxPage': commentMaxPage(_field(comment, 'commenttotal'), limit),
    };
  }

  @override
  Future<Map<String, dynamic>> getHotComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 20,
  ]) async {
    final songId = await getSongId(musicInfo);

    final requestObj2 = httpFetch(
      'https://u.y.qq.com/cgi-bin/musicu.fcg',
      RequestOptions(
        method: 'POST',
        body: {
          'comm': {
            'cv': 4747474,
            'ct': 24,
            'format': 'json',
            'inCharset': 'utf-8',
            'outCharset': 'utf-8',
            'notice': 0,
            'platform': 'yqq.json',
            'needNewCode': 1,
            'uin': 0,
          },
          'req': {
            'module': 'music.globalComment.CommentRead',
            'method': 'GetHotCommentList',
            'param': {
              'BizType': 1,
              'BizId': _string(songId),
              'LastCommentSeqNo': '',
              'PageSize': limit,
              'PageNum': page - 1,
              'HotType': 1,
              'WithAirborne': 0,
              'PicEnable': 1,
            },
          },
        },
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/113.0.0.0 Safari/537.36 Edg/113.0.0.0',
          'referer': 'https://y.qq.com/',
          'origin': 'https://y.qq.com',
        },
      ),
    );
    final resp = await requestObj2.promise;
    final body = resp.body;
    if (resp.statusCode != 200 ||
        pick(body, ['code']) != 0 ||
        pick(body, ['req', 'code']) != 0)
      throw Exception('获取热门评论失败');
    final comment = body['req']['data']['CommentList'];
    return {
      'source': 'tx',
      'comments': filterHotComment(
        _field(comment, 'Comments', missing: _missing),
      ),
      'total': _field(comment, 'Total'),
      'page': page,
      'limit': limit,
      'maxPage': commentMaxPage(_field(comment, 'Total'), limit),
    };
  }

  String _substring1(dynamic value) {
    if (value is! String)
      throw StateError('nickname.substring is not a function');
    return value.isEmpty ? '' : value.substring(1);
  }

  List<Map<String, dynamic>> filterNewComment(dynamic rawList) {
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
      final time = formatTime(_field(item, 'time', missing: _missing));
      final timeStr = legacyTruthy(time) ? dateFormat2(time!) : null;
      final middle = _field(item, 'middlecommentcontent');
      if (legacyTruthy(middle)) {
        final first = _field(middle, '0');
        _assign(first, 'avatarurl', _field(item, 'avatarurl'));
        _assign(first, 'praisenum', _field(item, 'praisenum'));
        _assign(item, 'avatarurl', null);
        _assign(item, 'praisenum', null);
        if (middle is! List)
          throw StateError('middle.reverse is not a function');
        final reversed = middle.reversed.toList();
        middle
          ..clear()
          ..addAll(reversed);
      }
      final rootId = _field(item, 'rootcommentid'),
          commentId = _field(item, 'commentid');
      final content = _field(item, 'rootcommentcontent'),
          nick = _field(item, 'rootcommentnick');
      final isRoot = legacyJsonEqual(rootId, commentId);
      return <String, dynamic>{
        'id': '${_id(item, 'rootcommentid')}_${_id(item, 'commentid')}',
        'rootId': rootId,
        'text': legacyTruthy(content)
            ? replaceEmoji(content).replaceAll(r'\n', '\n')
            : '',
        'time': isRoot ? time : null,
        'timeStr': isRoot ? timeStr : null,
        'userName': legacyTruthy(nick) ? _substring1(nick) : '',
        'avatar': _field(item, 'avatarurl'),
        'userId': _field(item, 'encrypt_rootcommentuin'),
        'likedCount': _field(item, 'praisenum'),
        'reply': legacyTruthy(middle)
            ? (middle as List).map((c) {
                final isCur = legacyJsonEqual(
                  _field(c, 'subcommentid'),
                  commentId,
                );
                return <String, dynamic>{
                  'id':
                      'sub_${_id(item, 'rootcommentid')}_${_id(c, 'subcommentid')}',
                  'text': replaceEmoji(
                    _field(c, 'subcommentcontent'),
                  ).replaceAll(r'\n', '\n'),
                  'time': isCur ? time : null,
                  'timeStr': isCur ? timeStr : null,
                  'userName': _substring1(_field(c, 'replynick')),
                  'avatar': _field(c, 'avatarurl'),
                  'userId': _field(c, 'encrypt_replyuin'),
                  'likedCount': _field(c, 'praisenum'),
                };
              }).toList()
            : <Map<String, dynamic>>[],
      };
    }).toList();
  }

  List<Map<String, dynamic>> filterHotComment(dynamic rawList) {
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
      final subComments = _field(item, 'SubComments'),
          content = _field(item, 'Content'),
          time = _field(item, 'PubTime'),
          pic = _field(item, 'Pic'),
          location = _field(item, 'Location');
      final data = <String, dynamic>{
        'id': '${_id(item, 'SeqNo')}_${_id(item, 'CmId')}',
        'rootId': _field(item, 'SeqNo'),
        'text': legacyTruthy(content)
            ? replaceEmoji(content).replaceAll(r'\n', '\n')
            : '',
        'time': legacyTruthy(time) ? formatTime(time) : null,
        'timeStr': legacyTruthy(time)
            ? _dateFormat2OrNull(formatTime(time))
            : null,
        'userName': _field(item, 'Nick') ?? '',
        'images': legacyTruthy(pic) ? [pic] : [],
        'avatar': _field(item, 'Avatar'),
        'location': legacyTruthy(location) ? location : '',
        'userId': _field(item, 'EncryptUin'),
        'likedCount': _field(item, 'PraiseNum'),
      };
      if (legacyTruthy(subComments) && subComments is! List)
        throw StateError('SubComments.map is not a function');
      data['reply'] = legacyTruthy(subComments)
          ? (subComments as List).map((c) {
              final time = _field(c, 'PubTime'), pic = _field(c, 'Pic');
              return <String, dynamic>{
                'id': 'sub_${_id(c, 'SeqNo')}_${_id(c, 'CmId')}',
                'text': replaceEmoji(
                  _field(c, 'Content'),
                ).replaceAll(r'\n', '\n'),
                'time': legacyTruthy(time) ? formatTime(time) : null,
                'timeStr': legacyTruthy(time)
                    ? _dateFormat2OrNull(formatTime(time))
                    : null,
                'userName': _field(c, 'Nick') ?? '',
                'avatar': _field(c, 'Avatar'),
                'images': legacyTruthy(pic) ? [pic] : [],
                'userId': _field(c, 'EncryptUin'),
                'likedCount': _field(c, 'PraiseNum'),
              };
            }).toList()
          : <Map<String, dynamic>>[];
      return data;
    }).toList();
  }

  String _dateFormat2OrNull(num? time) => time == null ? '' : dateFormat2(time);

  String replaceEmoji(dynamic msg) {
    if (msg is! String) throw StateError('content.match is not a function');
    final rxp = RegExp(r'^\[em\](e\d+)\[\/em\]$');
    final matches = RegExp(
      r'\[em\]e\d+\[\/em\]',
    ).allMatches(msg).map((m) => m.group(0)!).toSet();
    if (matches.isEmpty) return msg;
    for (final item in matches) {
      final code = item.replaceFirstMapped(rxp, (m) => m.group(1)!);
      msg = msg.replaceAll(item, _emojis[code] ?? '');
    }
    return msg;
  }

  num? formatTime(dynamic time) {
    final text = _string(time);
    return text.length < 10 ? null : legacyParseInt('${text}000');
  }
}

final comment = TxComment();
