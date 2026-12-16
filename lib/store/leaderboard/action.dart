import 'state.dart';

int _int(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.isFinite ? v.toInt() : 0;
  return num.tryParse(v?.toString() ?? '')?.toInt() ?? 0;
}

List<Map<String, dynamic>> _mapList(dynamic v) => v is List
    ? v.map((e) => e is Map<String, dynamic> ? e : Map<String, dynamic>.from(e as Map)).toList()
    : [];

class LeaderboardActions {
  void setBoard(Board board, Source source) {
    leaderboardState.boards[source] = board;
    leaderboardState.notify();
  }

  void setListDetailInfo(Source source, String id) {
    leaderboardState.listDetailInfo.source = source;
    leaderboardState.listDetailInfo.id = id;
    leaderboardState.notify();
  }

  /// result: core/leaderboard getListDetail 的返回 {list(新格式), total, page, limit, source}
  ListDetailInfo setListDetail(Map<String, dynamic> result, String id, int page) {
    final d = leaderboardState.listDetailInfo;
    final list = _mapList(result['list']);
    final total = _int(result['total']);
    final limit = _int(result['limit']);
    d.list = page == 1 ? [...list] : [...d.list, ...list];
    d.id = id;
    d.source = result['source']?.toString();
    if (page == 1 || (total != 0 && list.isNotEmpty)) {
      d.total = total;
    } else {
      d.total = limit * page;
    }
    d.limit = limit;
    d.page = page;
    d.maxPage = limit == 0 ? 0 : (d.total / limit).ceil();
    leaderboardState.notify();

    return d;
  }

  void clearListDetail() {
    final d = leaderboardState.listDetailInfo;
    d.list = [];
    d.id = '';
    d.source = null;
    d.total = 0;
    d.limit = 30;
    d.page = 1;
    d.maxPage = 1;
    d.key = null;
    leaderboardState.notify();
  }
}

final leaderboardActions = LeaderboardActions();
