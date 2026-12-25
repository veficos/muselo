import 'package:flutter/foundation.dart';

import '../../../config/global_data.dart' show muselo;
import '../../../utils/music_sdk/index.dart' as music;

/// 平台 id，或表示聚合搜索的 'all'。
typedef Source = String;

/// 某个来源的歌曲搜索结果与分页信息。total、maxPage、limit 保留接口原值（可能为 undefined 或非数字）。
class SearchMusicListInfo {
  /// 已加载的在线歌曲信息（新格式 Map）。
  List<Map<String, dynamic>> list;
  dynamic total;
  int page;
  dynamic maxPage;
  dynamic limit;
  String? key;
  SearchMusicListInfo({
    this.list = const [],
    this.total = 0,
    this.page = 1,
    this.maxPage = 0,
    this.limit = 30,
    this.key,
  });
}

/// 歌曲搜索状态：当前来源、支持歌曲搜索的平台列表（末尾固定为 'all'）与各来源的结果。
/// 平台源变化时刷新平台列表并通知监听者。
class SearchMusicStoreState extends ChangeNotifier {
  String searchText = '';
  Source source = 'kw';
  final List<Source> sources = [];
  final Map<Source, SearchMusicListInfo> listInfos = {
    'all': SearchMusicListInfo(
      page: 1,
      maxPage: 0,
      limit: 30,
      total: 0,
      list: [],
      key: null,
    ),
  };

  SearchMusicStoreState() {
    _refreshSources();
    muselo.platformRevision.addListener(() {
      _refreshSources();
      notifyListeners();
    });
  }

  /// 按当前平台源重建支持歌曲搜索的平台列表；已有结果保留。
  void _refreshSources() {
    sources.clear();
    for (final source in music.sources) {
      if (music.musicSdk[source.id]?.musicSearch == null) continue;
      sources.add(source.id);
      listInfos[source.id] ??= SearchMusicListInfo(
        page: 1,
        maxPage: 0,
        limit: 30,
        total: 0,
        list: [],
        key: '',
      );
    }
    sources.add('all');
  }

  void notify() => notifyListeners();
}

final searchMusicState = SearchMusicStoreState();
