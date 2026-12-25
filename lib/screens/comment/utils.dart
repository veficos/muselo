import '../../models/types.dart';
import '../../utils/legacy_string.dart' show legacyString;
import '../../utils/legacy_error.dart';
import '../../utils/legacy_undefined.dart' show legacyProperty;
import '../../utils/request.dart' show RequestCancelledException;
import '../../utils/index.dart';
import '../../utils/music_sdk/index.dart';

/// 一条评论：{id, text, images?, location?, timeStr?, userName, avatar?, userId?, likedCount?, replyNum?, reply}。
typedef CommentItem = Map<String, dynamic>;

/// 错误是否表示请求被取消。与原实现一致，按消息「取消请求」完全相等判断，而不是看显示文本是否包含它。
bool isCommentCancellation(Object error) => error is RequestCancelledException
    ? error.message == '取消请求'
    : error is Exception && error.toString() == 'Exception: 取消请求';

/// 把评论加载错误打印到控制台，不写入用户可见的错误日志。
///
/// 普通 [Exception] 视为原 JS 的 Error(message)，按「[Error: message]」格式输出；[messageOnly] 时只输出消息。
void logCommentError(Object error, {bool messageOnly = false}) {
  String? message;
  var name = 'Error';
  if (error is LegacyError) {
    message = error.message;
    name = error.name;
  } else if (error is RequestCancelledException) {
    message = error.message;
  } else if (error is Exception) {
    final display = error.toString();
    if (display.startsWith('Exception: ')) {
      message = display.substring('Exception: '.length);
    }
  }
  if (message == null) {
    // ignore: avoid_print
    print(messageOnly ? legacyString(legacyProperty(error, 'message')) : error);
    return;
  }
  final text = name.isEmpty ? message : message.isEmpty ? name : '$name: $message';
  // ignore: avoid_print
  print(messageOnly ? message : '[$text]');
}

// 平台没有评论接口（例如听友FM）时返回的空结果，界面会显示「还没有评论」。
Map<String, dynamic> _emptyComments(MusicInfo musicInfo, int page, int limit) =>
    {'source': musicInfo.source, 'comments': <dynamic>[], 'total': 0, 'page': page, 'limit': limit, 'maxPage': 1};

/// 获取最新评论，返回 {source, comments, total, page, limit, maxPage}。
///
/// 失败时最多重试 2 次，请求被取消则直接抛出。
Future<Map<String, dynamic>> getNewComment(MusicInfo musicInfo, int page, int limit, [int retryNum = 0]) async {
  if (musicSdk[musicInfo.source]?.comment == null) return _emptyComments(musicInfo, page, limit);
  try {
    return await musicSdk[musicInfo.source]!.comment!.getComment(toOldMusicInfo(musicInfo), page, limit);
  } catch (error) {
    logCommentError(error, messageOnly: true);
    if (isCommentCancellation(error) || ++retryNum > 2) rethrow;
    return getNewComment(musicInfo, page, limit, retryNum);
  }
}

/// 获取热门评论，返回格式与重试规则同 [getNewComment]。
Future<Map<String, dynamic>> getHotComment(MusicInfo musicInfo, int page, int limit, [int retryNum = 0]) async {
  if (musicSdk[musicInfo.source]?.comment == null) return _emptyComments(musicInfo, page, limit);
  try {
    return await musicSdk[musicInfo.source]!.comment!.getHotComment(toOldMusicInfo(musicInfo), page, limit);
  } catch (error) {
    logCommentError(error, messageOnly: true);
    if (isCommentCancellation(error) || ++retryNum > 2) rethrow;
    return getHotComment(musicInfo, page, limit, retryNum);
  }
}

/// 按 id 去重，保留首次出现的评论。
List<CommentItem> filterList(List<CommentItem> list) {
  final set = <String>{};
  return list.where((c) => set.add(c.containsKey('id') ? legacyString(c['id']) : 'undefined')).toList();
}
