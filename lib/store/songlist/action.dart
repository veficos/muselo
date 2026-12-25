import 'state.dart';
import '../../config/legacy_values.dart' show legacyNumber, legacyTruthy;
import '../../utils/legacy_undefined.dart' show legacyProperty;

int _int(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.isFinite ? v.toInt() : 0;
  return num.tryParse(v?.toString() ?? '')?.toInt() ?? 0;
}

List<Map<String, dynamic>> _mapList(dynamic v) => v is List ? v.map((e) => Map<String, dynamic>.from(e as Map)).toList() : [];

// 非首页且没有总数或没有数据时，把总数视为 limit × page，使当前页成为最后一页（setList 与 setListDetail 相同）。

/// 歌单广场与歌单详情状态的修改入口，每次修改后通知监听者。
class SonglistActions {
  void setTags(TagInfo tagInfo, Source source) {
    songlistState.tags[source] = tagInfo;
    songlistState.notify();
  }

  void setListInfo(Source source, String tagId, String sortId) {
    songlistState.listInfo.source = source;
    songlistState.listInfo.tagId = tagId;
    songlistState.listInfo.sortId = sortId;
    songlistState.notify();
  }

  /// 写入歌单广场第 [page] 页（musicSdk songList.getList 的返回：list、total、page、limit、source）；第 1 页替换，之后追加。
  ListInfo setList(Map<String, dynamic> result, String tagId, String sortId, int page) {
    final listInfo = songlistState.listInfo;
    final list = _mapList(result['list']);
    final total = _int(result['total']);
    final limit = _int(result['limit']);
    listInfo.list = page == 1 ? [...list] : [...listInfo.list, ...list];
    if (page == 1 || (total != 0 && list.isNotEmpty)) {
      listInfo.total = total;
    } else {
      listInfo.total = limit * page;
    }
    listInfo.limit = limit;
    listInfo.page = page;
    listInfo.source = result['source'].toString();
    listInfo.tagId = tagId;
    listInfo.sortId = sortId;
    listInfo.maxPage = limit == 0 ? 0 : (listInfo.total / limit).ceil();
    songlistState.notify();

    return listInfo;
  }

  /// 清空歌单广场列表。
  void clearList() {
    final listInfo = songlistState.listInfo;
    listInfo.list = [];
    listInfo.total = 0;
    listInfo.page = 1;
    listInfo.key = '';
    listInfo.maxPage = 1;
    songlistState.notify();
  }

  void setListDetailInfo(Source source, String id) {
    songlistState.listDetailInfo.source = source;
    songlistState.listDetailInfo.id = id;
    songlistState.notify();
  }

  /// 写入歌单详情第 [page] 页（core/songlist 中 getListDetail 的返回：list、total、page、limit、source、info）。
  /// total 保留原值，无法换算时 maxPage 为 NaN。
  ListDetailInfo setListDetail(Map<String, dynamic> result, String id, int page) {
    final d = songlistState.listDetailInfo;
    final list = (result['list'] as List).cast<Map<String, dynamic>>();
    final total = legacyProperty(result, 'total');
    final limit = _int(result['limit']);
    d.list = page == 1 ? [...list] : [...d.list, ...list];
    d.id = id;
    d.source = result['source'].toString();
    if (page == 1 || (legacyTruthy(total) && list.isNotEmpty)) {
      d.total = total;
    } else {
      d.total = limit * page;
    }
    d.limit = limit;
    d.page = page;
    d.info = {...(result['info'] is Map ? Map<String, dynamic>.from(result['info'] as Map) : <String, dynamic>{})};
    final maxPage = limit == 0 ? 0 : legacyNumber(d.total) / limit;
    d.maxPage = maxPage.isNaN ? maxPage : maxPage.ceil();
    songlistState.notify();

    return d;
  }

  /// 清空歌单详情，恢复默认分页参数。
  void clearListDetail() {
    final d = songlistState.listDetailInfo;
    d.list = [];
    d.id = '';
    d.source = 'kw';
    d.total = 0;
    d.limit = 30;
    d.page = 1;
    d.key = null;
    d.info = {};
    d.maxPage = 1;
    songlistState.notify();
  }
}

final songlistActions = SonglistActions();
