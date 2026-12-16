import 'dart:async';
import '../legacy_undefined.dart';
import 'api_source.dart' show sourceApiMethod;

/// 可取消的请求结果（对应 JS 中返回 `{ promise, cancelHttp }` 的对象）
class CancelableResult<T> {
  final Future<T> promise;
  final void Function() cancelHttp;
  CancelableResult(this.promise, [void Function()? cancel])
    : cancelHttp = cancel ?? _noop;
  static void _noop() {}
}

abstract class TipSearchApi {
  Future<List<dynamic>> search(String str);
}

abstract class MusicSearchApi {
  /// 返回 {list: [旧格式 musicInfo], allPage, total, limit, source}
  Future<Map<String, dynamic>> search(
    String str, [
    int page = 1,
    covariant dynamic limit = legacyUndefined,
    int retryNum = 0,
  ]);
}

abstract class LeaderboardApi {
  /// 返回 {list: [{id, name, bangid}], source}
  Future<Map<String, dynamic>> getBoards([int retryNum = 0]);

  /// 返回 {total, list: [旧格式], limit, page, source}
  Future<Map<String, dynamic>> getList(
    dynamic bangid,
    int page, [
    int retryNum = 0,
  ]);
}

abstract class SongListApi {
  /// [{name, tid, id}]
  List<Map<String, dynamic>> get sortList;

  /// {tags: [{name, list: [{parent_id, parent_name, id, name, source}]}], hotTag: [...], source}
  Future<Map<String, dynamic>> getTags([int tryNum = 0]);

  /// {list: [{play_count, id, author, name, time, img, grade, desc, source, total}], total, page, limit, source}
  Future<Map<String, dynamic>> getList(
    String sortId,
    String tagId,
    int page, [
    int tryNum = 0,
  ]);

  /// {list: [旧格式], page, limit, total, source, info: {name, img, desc, author, play_count}}
  Future<Map<String, dynamic>> getListDetail(
    String id,
    int page, [
    int tryNum = 0,
  ]);

  /// 搜索歌单 {list, limit, total, source}
  Future<Map<String, dynamic>> search(
    String text,
    int page, [
    covariant dynamic limit = 20,
    int retryNum = 0,
  ]);
}

abstract class HotSearchApi {
  /// {source, list: [String]}
  Future<Map<String, dynamic>> getList([int retryNum = 0]);
}

abstract class CommentApi {
  /// {source, comments: [...], total, page, limit, maxPage}
  Future<Map<String, dynamic>> getComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 20,
  ]);
  Future<Map<String, dynamic>> getHotComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 100,
  ]);
}

abstract class MusicSource {
  String get id;
  TipSearchApi? get tipSearch => null;
  MusicSearchApi? get musicSearch => null;
  LeaderboardApi? get leaderboard => null;
  SongListApi? get songList => null;
  HotSearchApi? get hotSearch => null;
  CommentApi? get comment => null;

  Future<void> init() async {}

  /// 获取播放链接：返回 {type, url}，默认交给当前音乐源脚本（api-source / 自定义源）处理。
  CancelableResult<Map<String, dynamic>> getMusicUrl(
    Map<String, dynamic> songInfo,
    String type,
  ) => sourceApiMethod(id, 'getMusicUrl')(songInfo, type);

  /// 获取歌词：返回 {lyric, tlyric, rlyric, muselolyric}
  CancelableResult<Map<String, dynamic>> getLyric(
    Map<String, dynamic> songInfo,
  );

  /// 获取封面；原版可成功返回 null 或解析后的非字符串值。
  Future<dynamic> getPic(Map<String, dynamic> songInfo);

  String getMusicDetailPageUrl(Map<String, dynamic> songInfo);
}
