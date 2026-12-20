import 'package:flutter/foundation.dart';

import '../../config/global_data.dart' show muselo;
import '../../utils/music_sdk/index.dart' as music;

/// Muselo.OnlineSource
typedef Source = String;

/// BoardItem: {id, name, bangid}
typedef BoardItem = Map<String, dynamic>;

/// Board: {list: BoardItem[], source}
typedef Board = Map<String, dynamic>;

class ListDetailInfo {
  /// Muselo.Music.MusicInfoOnline[]
  List<Map<String, dynamic>> list;
  int total;
  int maxPage;
  int page;
  Source? source;
  int limit;
  String? key;
  String id;
  ListDetailInfo({List<Map<String, dynamic>>? list, this.total = 0, this.page = 1, this.maxPage = 1, this.limit = 30, this.key, this.source, this.id = ''})
      : list = list ?? [];
}

class LeaderboardStoreState extends ChangeNotifier {
  final List<Source> sources = [];
  final Map<Source, Board> boards = {};
  final ListDetailInfo listDetailInfo = ListDetailInfo();

  LeaderboardStoreState() {
    _refreshSources();
    muselo.platformRevision.addListener(() {
      _refreshSources();
      boards.clear();
      notifyListeners();
    });
  }

  /// 可用平台随平台源变化。
  void _refreshSources() {
    sources
      ..clear()
      ..addAll([for (final source in music.sources) if (music.musicSdk[source.id]?.leaderboard != null) source.id]);
  }

  void notify() => notifyListeners();
}

final leaderboardState = LeaderboardStoreState();
