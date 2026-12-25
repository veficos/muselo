// ignore_for_file: avoid_print
import '../store/hot_search/action.dart';
import '../store/hot_search/state.dart';
import '../utils/music_sdk/index.dart' show musicSdk;

export '../store/hot_search/state.dart' show Source, hotSearchState;

/// 获取热搜词列表，结果写入热搜 store 并返回。
///
/// [source] 为 `all` 时并发拉取所有平台（已有缓存的直接复用，单个平台失败按空列表处理）；
/// 否则只取该平台，有缓存时直接返回缓存。
Future<List<dynamic>> getList(Source source) async {
  if (source == 'all') {
    final task = <Future<Map<String, dynamic>>>[];
    for (final source in hotSearchState.sources) {
      if (source == 'all') continue;
      final cached = hotSearchState.sourceList[source];
      if (cached != null && cached.isNotEmpty) {
        task.add(Future.value(<String, dynamic>{'source': source, 'list': cached}));
      } else {
        final api = musicSdk[source]?.hotSearch;
        task.add((api != null ? api.getList() : Future<Map<String, dynamic>>.error(Exception('source not found: $source')))
            .catchError((Object err) {
          print(err);
          return <String, dynamic>{'source': source, 'list': <String>[]};
        }));
      }
    }
    final results = await Future.wait(task);
    return hotSearchActions.setList(source, results);
  } else {
    final cached = hotSearchState.sourceList[source];
    if (cached != null && cached.isNotEmpty) return cached;
    final api = musicSdk[source]?.hotSearch;
    if (api == null) {
      hotSearchActions.setList(source, <String>[]);
      return [];
    }
    final data = await api.getList().catchError((Object err) {
      print(err);
      return <String, dynamic>{'source': source, 'list': <String>[]};
    });
    return hotSearchActions.setList(source, data['list']);
  }
}
