import 'state.dart';

/// 各平台的热搜结果：`[{source, list: String[]}]`。
typedef Lists = List<Map<String, dynamic>>;

List<dynamic> _rawList(dynamic value) => (value as List).toList();

// 每个平台最多保留 20 个热词。
List<dynamic> _setList(String source, List<dynamic> list) {
  final l = hotSearchState.sourceList[source] = list.take(20).toList();
  return l;
}

/// 生成「全部」热词：统计各平台热词出现次数，按次数降序、同次数按字典序排列，
/// 取前 `平台数 × 10` 个。顺带为尚无数据的平台填入各自的前 20 个热词。
List<String> _setLists(Lists lists) {
  final wordsMap = <String, int>{};
  for (final item in lists) {
    final source = item['source'].toString();
    final list = _rawList(item['list']);
    if (hotSearchState.sourceList[source]?.isNotEmpty != true) hotSearchState.sourceList[source] = list.take(20).toList();
    for (var item in list) {
      item = item.trim();
      wordsMap[item] = (wordsMap[item] ?? 0) + 1;
    }
  }
  final wordsMapArr = wordsMap.entries.toList();
  wordsMapArr.sort((a, b) => a.key.compareTo(b.key));
  final indexed = wordsMapArr.asMap().entries.toList();
  indexed.sort((a, b) {
    final r = b.value.value - a.value.value;
    return r != 0 ? r : a.key - b.key;
  });
  final words = indexed.map((e) => e.value.key).toList();
  return hotSearchState.sourceList['all'] = words.take(hotSearchState.sources.length * 10).toList();
}

/// 热搜状态的修改入口。
class HotSearchActions {
  /// 写入热词并通知监听者，返回写入后的列表。
  /// [source] 为 'all' 时 [list] 是 [Lists]（各平台结果），否则是该平台的原始热词列表。
  List<dynamic> setList(Source source, dynamic list) {
    final List<dynamic> r;
    if (source == 'all') {
      r = _setLists((list as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } else {
      r = _setList(source, _rawList(list));
    }
    hotSearchState.notify();
    return r;
  }
}

final hotSearchActions = HotSearchActions();
