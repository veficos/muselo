import '../../models/types.dart';
import '../../utils/legacy_string.dart' show legacyString;
import '../../utils/legacy_error.dart';
import '../../utils/legacy_undefined.dart' show legacyProperty;
import '../../utils/request.dart' show RequestCancelledException;
import '../../utils/index.dart';
import '../../utils/music_sdk/index.dart';

/// Comment: {id, text, images?, location?, timeStr?, userName, avatar?, userId?, likedCount?, replyNum?, reply}
typedef CommentItem = Map<String, dynamic>;

/// Original compares error.message exactly, not a substring of its display text.
bool isCommentCancellation(Object error) => error is RequestCancelledException
    ? error.message == '取消请求'
    : error is Exception && error.toString() == 'Exception: 取消请求';

/// Keep comment diagnostics on the console, separate from the user's error log.
/// Ordinary provider exceptions represent the original JS Error(message).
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

/// 平台没有评论接口（例如听友FM）时的空结果，界面显示「还没有评论」。
Map<String, dynamic> _emptyComments(MusicInfo musicInfo, int page, int limit) =>
    {'source': musicInfo.source, 'comments': <dynamic>[], 'total': 0, 'page': page, 'limit': limit, 'maxPage': 1};

/// CommentInfo: {source, comments, total, page, limit, maxPage}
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

List<CommentItem> filterList(List<CommentItem> list) {
  final set = <String>{};
  return list.where((c) => set.add(c.containsKey('id') ? legacyString(c['id']) : 'undefined')).toList();
}
