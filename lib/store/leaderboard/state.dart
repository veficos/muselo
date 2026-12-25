import 'package:flutter/foundation.dart';

import '../../config/global_data.dart' show muselo;
import '../../utils/music_sdk/index.dart' as music;

/// 在线平台 id。
typedef Source = String;

/// 一个榜单：`{id, name, bangid}`。
typedef BoardItem = Map<String, dynamic>;

/// 一个平台的榜单集合：`{list: BoardItem[], source}`。
typedef Board = Map<String, dynamic>;

/// 当前打开的榜单详情及分页信息。
class ListDetailInfo {
  /// 已加载的在线歌曲信息列表。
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

/// 排行榜状态：支持排行榜的平台、各平台榜单缓存与当前榜单详情。
/// 平台源变化时刷新平台列表并清空榜单缓存。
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

  /// 按当前平台源重建支持排行榜的平台列表。
  void _refreshSources() {
    sources
      ..clear()
      ..addAll([for (final source in music.sources) if (music.musicSdk[source.id]?.leaderboard != null) source.id]);
  }

  void notify() => notifyListeners();
}

final leaderboardState = LeaderboardStoreState();
