import 'dart:async';

import '../../config/global_data.dart';
import '../legacy_error.dart';
import '../legacy_undefined.dart';
import 'base.dart';
import 'platform_def.dart';
import 'songlist_filter.dart' show filterTagParts;

// 等待平台源脚本初始化的上限：启动时脚本还在加载，首页等请求要先等它。
const _platformInitWait = Duration(seconds: 30);

/// 等平台源脚本初始化完成（启动时首页、排行榜要先知道有哪些平台），最多等 30 秒；超时不抛错。
Future<void> waitPlatformSources() async {
  if (muselo.apiInitResolved('platform')) return;
  await muselo.apiInitFuture('platform').timeout(_platformInitWait, onTimeout: () => false);
}

/// 由平台源脚本提供接口的平台：某项能力只有在平台源声明了对应 action 时才可用，否则为 null，界面不显示。
/// 播放地址不经平台源，仍由音乐源 / 音频源提供（见 [MusicSource.getMusicUrl]）。
class ScriptMusicSource extends MusicSource {
  ScriptMusicSource(this.id);

  @override
  final String id;

  /// 当前为该平台提供接口的平台源定义；没有时为 null。
  PlatformDef? get def => muselo.platformApis[id] as PlatformDef?;
  bool has(String action) => def?.has(action) ?? false;

  /// 调用平台源的 [action]；脚本还在初始化时先等待。没有平台源提供该 action 时抛 [LegacyError]。
  Future<dynamic> call(String action, Map<String, dynamic> info) async {
    if (!muselo.apiInitResolved('platform')) {
      await muselo.apiInitFuture('platform').timeout(_platformInitWait, onTimeout: () => false);
    }
    final d = def;
    if (d == null || !d.has(action)) throw LegacyError('No platform source provides $id $action');
    return d.call(action, info);
  }

  /// 同 [call]，但要求结果是 Map，否则抛 [LegacyError]。
  Future<Map<String, dynamic>> callMap(String action, Map<String, dynamic> info) async {
    final res = await call(action, info);
    if (res is! Map) throw LegacyError('failed');
    return Map<String, dynamic>.from(res);
  }

  @override
  TipSearchApi? get tipSearch => has('search.tip') ? _TipSearch(this) : null;
  @override
  MusicSearchApi? get musicSearch => has('search.music') ? _MusicSearch(this) : null;
  @override
  LeaderboardApi? get leaderboard => has('leaderboard.boards') && has('leaderboard.list') ? _Leaderboard(this) : null;
  @override
  SongListApi? get songList => has('songList.list') && has('songList.detail') ? (_songList ??= _SongList(this)) : null;
  _SongList? _songList;
  @override
  HotSearchApi? get hotSearch => has('search.hot') ? _HotSearch(this) : null;
  @override
  CommentApi? get comment => has('comment.latest') || has('comment.hot') ? _Comment(this) : null;
  @override
  SingerApi? get singer => has('singer.find') && has('singer.songs') ? _Singer(this) : null;
  @override
  AlbumApi? get album => has('album.songs') ? _Album(this) : null;

  @override
  CancelableResult<Map<String, dynamic>> getLyric(Map<String, dynamic> songInfo) => CancelableResult(_lyric(songInfo));

  // 平台源存在但不提供歌词（如音频类平台）时返回空歌词，与原内置实现一致，不视为失败。
  Future<Map<String, dynamic>> _lyric(Map<String, dynamic> songInfo) async {
    await waitPlatformSources();
    if (def != null && !has('music.lyric')) return {'lyric': '', 'tlyric': '', 'rlyric': '', 'muselolyric': ''};
    return callMap('music.lyric', {'musicInfo': songInfo});
  }

  @override
  Future<dynamic> getPic(Map<String, dynamic> songInfo) => call('music.pic', {'musicInfo': songInfo});

  @override
  String getMusicDetailPageUrl(Map<String, dynamic> songInfo) => platformDetailUrl(def?.meta['detailUrl'], songInfo) ?? '';
}

/// 按平台源声明的 `detailUrl` 生成歌曲详情页地址。[rule] 可以是模板字符串，或 `[{when, url}]` 规则列表
/// （`when` 是匹配 songmid 的正则，取第一条命中的）。占位符为 `{字段}`，或 `{字段|before:分隔符}` 只取分隔符之前的部分。
/// 没有可用模板时返回 null。
String? platformDetailUrl(dynamic rule, Map<String, dynamic> songInfo) {
  String? template;
  if (rule is String) {
    template = rule;
  } else if (rule is List) {
    final songmid = songInfo['songmid']?.toString() ?? '';
    for (final r in rule) {
      if (r is! Map || r['url'] is! String) continue;
      final when = r['when'];
      if (when is String && !RegExp(when).hasMatch(songmid)) continue;
      template = r['url'] as String;
      break;
    }
  }
  if (template == null || template.isEmpty) return null;
  return template.replaceAllMapped(RegExp(r'\{(\w+)(?:\|before:([^}]*))?\}'), (m) {
    var value = songInfo[m[1]!]?.toString() ?? '';
    final sep = m[2];
    if (sep != null && sep.isNotEmpty) {
      final i = value.indexOf(sep);
      if (i >= 0) value = value.substring(0, i);
    }
    return value;
  });
}

int _int(dynamic v, int fallback) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? fallback;

class _TipSearch extends TipSearchApi {
  final ScriptMusicSource s;
  _TipSearch(this.s);
  @override
  Future<List<dynamic>> search(String str) async {
    final res = await s.call('search.tip', {'keyword': str});
    return res is List ? res : const [];
  }
}

class _MusicSearch extends MusicSearchApi {
  final ScriptMusicSource s;
  _MusicSearch(this.s);
  @override
  Future<Map<String, dynamic>> search(String str, [int page = 1, dynamic limit = legacyUndefined, int retryNum = 0]) =>
      s.callMap('search.music', {'keyword': str, 'page': page, if (limit is num) 'limit': limit});
}

class _Leaderboard extends LeaderboardApi {
  final ScriptMusicSource s;
  _Leaderboard(this.s);
  @override
  Future<Map<String, dynamic>> getBoards([int retryNum = 0]) => s.callMap('leaderboard.boards', {});
  @override
  Future<Map<String, dynamic>> getList(dynamic bangid, int page, [int retryNum = 0]) =>
      s.callMap('leaderboard.list', {'bangid': bangid, 'page': page});
}

class _SongList extends SongListApi {
  final ScriptMusicSource s;
  _SongList(this.s);

  Map<String, dynamic> get _meta {
    final m = s.def?.meta['songList'];
    return m is Map ? Map<String, dynamic>.from(m) : const {};
  }

  @override
  List<Map<String, dynamic>> get sortList => [
        for (final item in (_meta['sortList'] is List ? _meta['sortList'] as List : const []))
          if (item is Map) Map<String, dynamic>.from(item),
      ];

  @override
  Set<String>? get multiSelectTagGroups {
    final groups = _meta['multiSelectTagGroups'];
    return groups is List ? {for (final g in groups) g.toString()} : null;
  }

  // 最近一次取到的分类：标签 id → 所属分组的 sortId（仅记录只在某个排序下显示的分组）。
  final Map<String, String> _tagSort = {};

  @override
  Future<Map<String, dynamic>> getTags([int tryNum = 0]) async {
    final res = await s.callMap('songList.tags', {});
    _tagSort.clear();
    for (final group in (res['tags'] is List ? res['tags'] as List : const [])) {
      if (group is! Map || group['sortId'] == null) continue;
      for (final tag in (group['list'] is List ? group['list'] as List : const [])) {
        if (tag is Map && tag['id'] != null) _tagSort[tag['id'].toString()] = group['sortId'].toString();
      }
    }
    return res;
  }

  @override
  String normalizeTagId(String sortId, String tagId) {
    if (multiSelectTagGroups == null) return tagId;
    return [
      for (final p in filterTagParts(tagId))
        if (_tagSort[p] == null || _tagSort[p] == sortId) p,
    ].join('|');
  }

  @override
  Future<Map<String, dynamic>> getList(String sortId, String tagId, int page, [int tryNum = 0]) =>
      s.callMap('songList.list', {'sortId': sortId, 'tagId': tagId, 'page': page});

  @override
  Future<Map<String, dynamic>> getListDetail(String id, int page, [int tryNum = 0]) =>
      s.callMap('songList.detail', {'id': id, 'page': page});

  @override
  Future<Map<String, dynamic>> search(String text, int page, [dynamic limit = 20, int retryNum = 0]) =>
      s.callMap('songList.search', {'keyword': text, 'page': page, 'limit': _int(limit, 20)});
}

class _HotSearch extends HotSearchApi {
  final ScriptMusicSource s;
  _HotSearch(this.s);
  @override
  Future<Map<String, dynamic>> getList([int retryNum = 0]) => s.callMap('search.hot', {});
}

class _Comment extends CommentApi {
  final ScriptMusicSource s;
  _Comment(this.s);
  @override
  Future<Map<String, dynamic>> getComment(Map<String, dynamic> musicInfo, [int page = 1, int limit = 20]) =>
      s.callMap('comment.latest', {'musicInfo': musicInfo, 'page': page, 'limit': limit});
  @override
  Future<Map<String, dynamic>> getHotComment(Map<String, dynamic> musicInfo, [int page = 1, int limit = 100]) =>
      s.callMap('comment.hot', {'musicInfo': musicInfo, 'page': page, 'limit': limit});
}

class _Singer extends SingerApi {
  final ScriptMusicSource s;
  _Singer(this.s);

  @override
  int get limit {
    final m = s.def?.meta['singer'];
    return m is Map ? _int(m['limit'], 50) : 50;
  }

  @override
  Future<Map<String, dynamic>?> find(String name) async {
    final res = await s.call('singer.find', {'name': name});
    return res is Map ? Map<String, dynamic>.from(res) : null;
  }

  @override
  Future<Map<String, dynamic>> getSongs(String singerId, int page) => s.callMap('singer.songs', {'id': singerId, 'page': page});
}

class _Album extends AlbumApi {
  final ScriptMusicSource s;
  _Album(this.s);

  @override
  int get limit {
    final m = s.def?.meta['album'];
    return m is Map ? _int(m['limit'], 50) : 50;
  }

  @override
  Future<Map<String, dynamic>> getSongs(String albumId, int page) => s.callMap('album.songs', {'id': albumId, 'page': page});
}
