import 'package:flutter/foundation.dart';

import '../../../utils/music_sdk/index.dart' as music;

/// Muselo.OnlineSource | 'all'
typedef Source = String;

class SearchMusicListInfo {
  /// Muselo.Music.MusicInfoOnline[]（新格式 Map）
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
    for (final source in music.sources) {
      if (music.musicSdk[source.id]?.musicSearch == null) continue;
      sources.add(source.id);
      listInfos[source.id] = SearchMusicListInfo(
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
