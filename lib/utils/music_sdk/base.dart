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
  /// 分组可带 `sortId`：只在该排序下显示（例如听友FM 有声小说与评书各自的类型）。
  Future<Map<String, dynamic>> getTags([int tryNum = 0]);

  /// 不为 null 时分类按多条件筛选处理（见 songlist_filter.dart）：值为允许同时选中多个标签的组。
  Set<String>? get multiSelectTagGroups => null;

  /// 切换排序后校正分类 id，去掉新排序下无效的标签。
  String normalizeTagId(String sortId, String tagId) => tagId;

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

/// 歌手：按名字找到平台上的歌手，再分页取他的歌曲（参考 listen1 的 artist 页）。
abstract class SingerApi {
  /// 每页歌曲数。
  int get limit => 50;

  /// 按名字查找歌手：返回 {id, name, img}（img 可为空）；找不到返回 null。
  Future<Map<String, dynamic>?> find(String name);

  /// 歌手的歌曲第 [page] 页（从 1 开始，按热度）：{list: [旧格式 musicInfo], total}
  Future<Map<String, dynamic>> getSongs(String singerId, int page);
}

/// 专辑：按歌曲里的 albumId 分页取专辑的歌曲。
abstract class AlbumApi {
  /// 每页歌曲数。
  int get limit => 50;

  /// 专辑 [albumId] 的歌曲第 [page] 页（从 1 开始）：{list: [旧格式 musicInfo], total, info: {name, img, singer, desc}}
  Future<Map<String, dynamic>> getSongs(String albumId, int page);
}

String _singerKey(String name) => name.replaceAll(RegExp(r'\s+'), '').toLowerCase();

/// 从平台返回的候选歌手里按名字挑：名字或别名完全一致（忽略大小写与空白）优先，否则取第一个。
/// 每个候选是 {id, name, img?, alias?: List}。
Map<String, dynamic>? pickSinger(String name, Iterable<Map<String, dynamic>> candidates) {
  final key = _singerKey(name);
  final list = candidates.where((c) => (c['id']?.toString() ?? '').isNotEmpty).toList();
  for (final c in list) {
    final names = [c['name'], ...?(c['alias'] as List?)].map((e) => _singerKey(e?.toString() ?? ''));
    if (names.contains(key)) return c;
  }
  return list.firstOrNull;
}

abstract class MusicSource {
  String get id;
  TipSearchApi? get tipSearch => null;
  MusicSearchApi? get musicSearch => null;
  LeaderboardApi? get leaderboard => null;
  SongListApi? get songList => null;
  HotSearchApi? get hotSearch => null;
  CommentApi? get comment => null;
  SingerApi? get singer => null;
  AlbumApi? get album => null;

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
