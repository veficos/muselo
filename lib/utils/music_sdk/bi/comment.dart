import '../../index.dart' show dateFormat2;
import '../base.dart';
import 'utils.dart';

/// 视频评论（/x/v2/reply/main，type=1 为视频，oid 为 aid）。
class BiComment extends CommentApi {
  Future<String> _aid(Map<String, dynamic> musicInfo) async {
    final aid = musicInfo['aid']?.toString() ?? '';
    if (aid.isNotEmpty) return aid;
    final songmid = musicInfo['songmid']?.toString() ?? '';
    if (songmid.startsWith('au')) throw Exception('bilibili: audio comments are not supported');
    final view = await biView(biParseSongmid(songmid).$1);
    final resolved = view['aid']?.toString() ?? '';
    if (resolved.isEmpty) throw Exception('bilibili: no aid');
    musicInfo['aid'] = resolved;
    return resolved;
  }

  /// 下一页的游标：`aid/mode/页码` → next。
  final Map<String, String> _cursors = {};

  /// mode 2 为最新、3 为热门。未登录时哔哩哔哩每种排序只给 3 条评论（is_end 为 true），
  /// 总数仍是真实的评论数；登录态放开后按游标继续翻页。
  Future<Map<String, dynamic>> _get(Map<String, dynamic> musicInfo, int page, int limit, int mode) async {
    final aid = await _aid(musicInfo);
    final key = '$aid/$mode';
    final next = page == 1 ? '0' : _cursors['$key/$page'];
    if (next == null) throw Exception('bilibili: missing comment cursor');
    final data = await biGet('https://api.bilibili.com/x/v2/reply/main?type=1&oid=$aid&mode=$mode&next=$next&ps=$limit');
    final info = data is Map ? data : const {};
    final replies = info['replies'] is List ? info['replies'] as List : const [];
    final cursor = info['cursor'] as Map? ?? const {};
    final total = (cursor['all_count'] as num?)?.toInt() ?? replies.length;
    final end = cursor['is_end'] == true || replies.isEmpty;
    if (!end) _cursors['$key/${page + 1}'] = cursor['next'].toString();
    return {
      'source': 'bi',
      'comments': [for (final r in replies) if (r is Map) _comment(r)],
      'total': total,
      'page': page,
      'limit': limit,
      'maxPage': end ? page : page + 1,
    };
  }

  Map<String, dynamic> _comment(Map r, {bool reply = false}) {
    final member = r['member'] as Map? ?? const {};
    final content = r['content'] as Map? ?? const {};
    final pictures = content['pictures'] is List ? content['pictures'] as List : const [];
    final location = ((r['reply_control'] as Map?)?['location'])?.toString().replaceFirst('IP属地：', '');
    final ctime = (r['ctime'] as num?) ?? 0;
    return {
      'id': r['rpid_str'] ?? r['rpid']?.toString(),
      'text': content['message']?.toString() ?? '',
      if (pictures.isNotEmpty) 'images': [for (final p in pictures) if (p is Map) biImage(p['img_src'])],
      if (location != null && location.isNotEmpty) 'location': location,
      'time': ctime * 1000,
      'timeStr': dateFormat2(ctime * 1000),
      'userName': member['uname']?.toString() ?? '',
      'avatar': biImage(member['avatar']),
      'userId': member['mid']?.toString(),
      'likedCount': reply ? null : r['like'],
      'replyNum': reply ? null : r['rcount'],
      'reply': reply || r['replies'] is! List
          ? <Map<String, dynamic>>[]
          : [for (final c in r['replies'] as List) if (c is Map) _comment(c, reply: true)],
    };
  }

  @override
  Future<Map<String, dynamic>> getComment(Map<String, dynamic> musicInfo, [int page = 1, int limit = 20]) =>
      _get(musicInfo, page, limit, 2);

  @override
  Future<Map<String, dynamic>> getHotComment(Map<String, dynamic> musicInfo, [int page = 1, int limit = 100]) =>
      _get(musicInfo, page, limit, 3);
}
