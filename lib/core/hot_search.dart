// ignore_for_file: avoid_print
import '../store/hot_search/action.dart';
import '../store/hot_search/state.dart';
import '../utils/music_sdk/index.dart' show musicSdk;

export '../store/hot_search/state.dart' show Source, hotSearchState;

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
