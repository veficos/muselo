import 'state.dart';

int _int(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.isFinite ? v.toInt() : 0;
  return num.tryParse(v?.toString() ?? '')?.toInt() ?? 0;
}

List<Map<String, dynamic>> _mapList(dynamic v) => v is List
    ? v.map((e) => e is Map<String, dynamic> ? e : Map<String, dynamic>.from(e as Map)).toList()
    : [];

/// 排行榜状态的修改入口，每次修改后通知监听者。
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

  /// 写入榜单第 [page] 页的结果（core/leaderboard 中 getListDetail 的返回：list、total、page、limit、source）。
  /// 第 1 页替换列表，之后追加。非首页且没有总数或没有数据时把总数视为 limit × page，使该页成为最后一页。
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

  /// 清空榜单详情，恢复默认分页参数。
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
