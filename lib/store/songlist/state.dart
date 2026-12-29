import 'package:flutter/foundation.dart';

import '../../config/global_data.dart' show muselo;
import '../../utils/music_sdk/index.dart' as music;

/// 在线平台 id，如 'kw'。
typedef Source = String;

/// 排序项：{name, tid, id}。
typedef SortInfo = Map<String, dynamic>;

/// 平台分类数据：{tags: [{name, list: [TagInfoItem]}], hotTag: [TagInfoItem], source}。
typedef TagInfo = Map<String, dynamic>;

/// 歌单列表项：{play_count?, id, author, name, time?, img?, desc?, source, total?}。
typedef ListInfoItem = Map<String, dynamic>;

/// 歌单广场当前一页的列表及其分页、筛选条件。
class ListInfo {
  List<ListInfoItem> list;
  int total;
  int page;
  int limit;
  int maxPage;
  String? key;
  Source source;
  String tagId;
  String sortId;
  ListInfo({
    List<ListInfoItem>? list,
    this.total = 0,
    this.page = 1,
    this.limit = 30,
    this.maxPage = 1,
    this.key,
    this.source = 'kw',
    this.tagId = '',
    this.sortId = '',
  }) : list = list ?? [];
}

/// 当前打开的歌单详情：歌曲分页与歌单信息。
class ListDetailInfo {
  /// 在线歌曲信息列表（MusicInfoOnline 结构）。
  List<Map<String, dynamic>> list;
  Source source;
  dynamic total;
  int page;
  int limit;
  num maxPage;
  String? key;
  String id;

  /// 歌单元信息：{name?, img?, desc?, author?, play_count?}。
  Map<String, dynamic> info;
  ListDetailInfo({
    List<Map<String, dynamic>>? list,
    this.source = 'kw',
    this.total = 0,
    this.page = 1,
    this.limit = 30,
    this.maxPage = 1,
    this.key,
    this.id = '',
    Map<String, dynamic>? info,
  })  : list = list ?? [],
        info = info ?? {};
}

/// 歌单模块的全局状态：可用平台、各平台排序与分类缓存、当前列表与详情。
/// 平台源变化（`muselo.platformRevision`）时重建平台列表并清空分类缓存。
class SonglistStoreState extends ChangeNotifier {
  final List<Source> sources = [];
  final Map<Source, List<SortInfo>> sortList = {};
  final Map<Source, TagInfo> tags = {};
  final ListInfo listInfo = ListInfo();
  final ListDetailInfo listDetailInfo = ListDetailInfo();

  SonglistStoreState() {
    _refreshSources();
    muselo.platformRevision.addListener(() {
      _refreshSources();
      tags.clear();
      notifyListeners();
    });
  }

  /// 只收录提供歌单能力的平台。
  void _refreshSources() {
    sources.clear();
    sortList.clear();
    for (final source in music.sources) {
      final songList = music.musicSdk[source.id]?.songList;
      if (songList == null) continue;
      sources.add(source.id);
      sortList[source.id] = songList.sortList;
    }
  }

  void notify() => notifyListeners();
}

final songlistState = SonglistStoreState();

/// 歌单页当前的排序 id；分类面板据此只显示该排序下的分组（如某些平台的有声小说 / 评书各有一套类型）。
final songlistActiveSortId = ValueNotifier<String>('');

/// [source] 的分类按多条件筛选时返回可多选的分组名，否则为 null（见 utils/music_sdk/songlist_filter.dart）。
Set<String>? songlistMultiSelectGroups(String source) => music.musicSdk[source]?.songList?.multiSelectTagGroups;
