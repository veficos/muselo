import 'package:flutter/foundation.dart';

import '../../../config/global_data.dart' show muselo;
import '../../../utils/music_sdk/index.dart' as music;
import '../../songlist/state.dart' show ListInfoItem;

export '../../songlist/state.dart' show ListInfoItem;

/// Muselo.OnlineSource | 'all'
typedef Source = String;

/// 对应 `Omit<ListInfo, 'source' | 'maxPage'>`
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

  /// 可用平台随平台源变化。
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
