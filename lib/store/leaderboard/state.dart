import 'package:flutter/foundation.dart';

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
    for (final source in music.sources) {
      if (music.musicSdk[source.id]?.leaderboard == null) continue;
      sources.add(source.id);
    }
  }

  void notify() => notifyListeners();
}

final leaderboardState = LeaderboardStoreState();
