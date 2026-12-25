import 'package:flutter/foundation.dart';

import '../../../config/global_data.dart' show muselo;
import '../../../utils/music_sdk/index.dart' as music;
import '../../songlist/state.dart' show ListInfoItem;

export '../../songlist/state.dart' show ListInfoItem;

/// 平台 id，或表示聚合搜索的 'all'。
typedef Source = String;

/// 某个来源的歌单搜索结果与分页信息（歌单列表信息去掉 source 与 maxPage 字段）。
class SearchListInfo {
  List<ListInfoItem> list;
  dynamic total;
  int page;
  dynamic limit;
  String? key;
  String tagId;
  String sortId;
  SearchListInfo({
    List<ListInfoItem>? list,
    this.total = 0,
    this.page = 1,
    this.limit = 20,
    this.key,
    this.tagId = '',
    this.sortId = '',
  }) : list = list ?? [];
}

/// 歌单搜索状态：当前来源、支持歌单的平台列表（末尾固定为 'all'）、各来源结果，
/// 以及「全部」聚合时每个平台的总页数 [maxPages]。平台源变化时刷新平台列表。
class SearchSonglistStoreState extends ChangeNotifier {
  String searchText = '';
  Source source = 'kw';
  final List<Source> sources = [];
  final Map<Source, SearchListInfo> listInfos = {
    'all': SearchListInfo(
      page: 1,
      limit: 15,
      total: 0,
      list: [],
      key: null,
      tagId: '',
      sortId: '',
    ),
  };
  final Map<Source, dynamic> maxPages = {};

  SearchSonglistStoreState() {
    _refreshSources();
    muselo.platformRevision.addListener(() {
      _refreshSources();
      notifyListeners();
    });
  }

  /// 按当前平台源重建支持歌单的平台列表；已有结果保留。
  void _refreshSources() {
    sources.clear();
    for (final source in music.sources) {
      if (music.musicSdk[source.id]?.songList == null) continue;
      sources.add(source.id);
      listInfos[source.id] ??= SearchListInfo(
        page: 1,
        limit: 18,
        total: 0,
        list: [],
        key: null,
        tagId: '',
        sortId: '',
      );
    }
    sources.add('all');
  }

  void notify() => notifyListeners();
}

final searchSonglistState = SearchSonglistStoreState();
