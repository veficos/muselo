import 'dart:async';
import '../legacy_undefined.dart';
import 'api_source.dart' show sourceApiMethod;

// 在线平台能力的抽象接口。返回值沿用原版 JS 的 Map 结构，歌曲为「旧格式 musicInfo」。

/// 可取消的请求结果，对应原版 JS 返回的 `{ promise, cancelHttp }`；未提供取消函数时 cancelHttp 为空操作。
class CancelableResult<T> {
  final Future<T> promise;
  final void Function() cancelHttp;
  CancelableResult(this.promise, [void Function()? cancel])
    : cancelHttp = cancel ?? _noop;
  static void _noop() {}
}

/// 搜索联想词。
abstract class TipSearchApi {
  Future<List<dynamic>> search(String str);
}

/// 歌曲搜索。
abstract class MusicSearchApi {
  /// 返回 {list: [旧格式 musicInfo], allPage, total, limit, source}。
  Future<Map<String, dynamic>> search(
    String str, [
    int page = 1,
    covariant dynamic limit = legacyUndefined,
    int retryNum = 0,
  ]);
}

/// 排行榜。
abstract class LeaderboardApi {
  /// 全部榜单：{list: [{id, name, bangid}], source}。
  Future<Map<String, dynamic>> getBoards([int retryNum = 0]);

  /// 榜单 [bangid] 第 [page] 页：{total, list: [旧格式 musicInfo], limit, page, source}。
  Future<Map<String, dynamic>> getList(
    dynamic bangid,
    int page, [
    int retryNum = 0,
  ]);
}

/// 歌单广场。
abstract class SongListApi {
  /// 排序方式：[{name, tid, id}]。
  List<Map<String, dynamic>> get sortList;

  /// 分类标签：{tags: [{name, list: [{parent_id, parent_name, id, name, source}]}], hotTag: [...], source}。
  /// 分组可带 `sortId`，表示只在该排序下显示（例如有声小说与评书各有一套类型）。
  Future<Map<String, dynamic>> getTags([int tryNum = 0]);

  /// 非 null 时分类按多条件筛选处理（见 songlist_filter.dart），值为允许同时选中多个标签的分组。
  Set<String>? get multiSelectTagGroups => null;

  /// 切换排序后校正分类 id，去掉在新排序下无效的标签；默认原样返回。
  String normalizeTagId(String sortId, String tagId) => tagId;

  /// 歌单列表：{list: [{play_count, id, author, name, time, img, grade, desc, source, total}], total, page, limit, source}。
  Future<Map<String, dynamic>> getList(
    String sortId,
    String tagId,
    int page, [
    int tryNum = 0,
  ]);

  /// 歌单详情：{list: [旧格式 musicInfo], page, limit, total, source, info: {name, img, desc, author, play_count}}。
  Future<Map<String, dynamic>> getListDetail(
    String id,
    int page, [
    int tryNum = 0,
  ]);

  /// 搜索歌单：{list, limit, total, source}。
  Future<Map<String, dynamic>> search(
    String text,
    int page, [
    covariant dynamic limit = 20,
    int retryNum = 0,
  ]);
}

/// 热门搜索词。
abstract class HotSearchApi {
  /// {source, list: [String]}。
  Future<Map<String, dynamic>> getList([int retryNum = 0]);
}

/// 歌曲评论。
abstract class CommentApi {
  /// 最新评论：{source, comments: [...], total, page, limit, maxPage}。
  Future<Map<String, dynamic>> getComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 20,
  ]);
  /// 热门评论，结构同 [getComment]。
  Future<Map<String, dynamic>> getHotComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 100,
  ]);
}

/// 歌手页：按名字找到平台上的歌手，再分页取其歌曲（参考 listen1 的 artist 页）。
abstract class SingerApi {
  /// 每页歌曲数。
  int get limit => 50;

  /// 按名字查找歌手，返回 {id, name, img}（img 可为空）；找不到返回 null。
  Future<Map<String, dynamic>?> find(String name);

  /// 歌手歌曲第 [page] 页（从 1 开始，按热度排序）：{list: [旧格式 musicInfo], total}。
  Future<Map<String, dynamic>> getSongs(String singerId, int page);
}

/// 专辑页：按歌曲里的 albumId 分页取专辑歌曲。
abstract class AlbumApi {
  /// 每页歌曲数。
  int get limit => 50;

  /// 专辑 [albumId] 的歌曲第 [page] 页（从 1 开始）：{list: [旧格式 musicInfo], total, info: {name, img, singer, desc}}。
  Future<Map<String, dynamic>> getSongs(String albumId, int page);
}

/// 一个在线平台：各能力为 null 表示该平台不支持。
abstract class MusicSource {
  /// 平台 id，如 'kw'。
  String get id;
  TipSearchApi? get tipSearch => null;
  MusicSearchApi? get musicSearch => null;
  LeaderboardApi? get leaderboard => null;
  SongListApi? get songList => null;
  HotSearchApi? get hotSearch => null;
  CommentApi? get comment => null;
  SingerApi? get singer => null;
  AlbumApi? get album => null;

  /// 平台初始化；默认什么都不做。
  Future<void> init() async {}

  /// 获取播放地址 {type, url}；默认交给负责该平台的源脚本（见 [sourceApiMethod]）。
  CancelableResult<Map<String, dynamic>> getMusicUrl(
    Map<String, dynamic> songInfo,
    String type,
  ) => sourceApiMethod(id, 'getMusicUrl')(songInfo, type);

  /// 获取歌词：{lyric, tlyric, rlyric, muselolyric}。
  CancelableResult<Map<String, dynamic>> getLyric(
    Map<String, dynamic> songInfo,
  );

  /// 获取封面地址；与原版一致，成功时也可能返回 null 或非字符串值。
  Future<dynamic> getPic(Map<String, dynamic> songInfo);

  /// 歌曲在平台网站上的详情页地址。
  String getMusicDetailPageUrl(Map<String, dynamic> songInfo);
}
