import 'package:flutter/foundation.dart';

import '../../config/global_data.dart' show muselo;
import '../../utils/music_sdk/index.dart' as music;

/// Muselo.OnlineSource
typedef Source = String;

/// SortInfo: {name, tid, id}
typedef SortInfo = Map<String, dynamic>;

/// TagInfo: {tags: [{name, list: [TagInfoItem]}], hotTag: [TagInfoItem], source}
typedef TagInfo = Map<String, dynamic>;

/// ListInfoItem: {play_count?, id, author, name, time?, img?, desc?, source, total?}
typedef ListInfoItem = Map<String, dynamic>;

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

class ListDetailInfo {
  /// Muselo.Music.MusicInfoOnline[]
  List<Map<String, dynamic>> list;
  Source source;
  dynamic total;
  int page;
  int limit;
  num maxPage;
  String? key;
  String id;

  /// {name?, img?, desc?, author?, play_count?}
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

  /// 可用平台及其排序随平台源变化。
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

/// 歌单页当前的排序 id：分类面板据此只显示该排序下的分组（例如听友FM 有声小说 / 评书各自的类型）。
final songlistActiveSortId = ValueNotifier<String>('');

/// [source] 的分类是否按多条件筛选（见 utils/music_sdk/songlist_filter.dart）；返回可多选的组。
Set<String>? songlistMultiSelectGroups(String source) => music.musicSdk[source]?.songList?.multiSelectTagGroups;
