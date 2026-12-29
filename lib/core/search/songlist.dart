// ignore_for_file: avoid_print
import '../../store/search/songlist/action.dart';
import '../../store/search/response_values.dart';
import '../../store/search/songlist/state.dart';
import '../../utils/legacy_string.dart';
import '../../utils/music_sdk/index.dart' show musicSdk;

export '../../store/search/songlist/action.dart' show SearchResult;
export '../../store/search/songlist/state.dart'
    show Source, ListInfoItem, searchSonglistState;

/// 设置当前歌单搜索来源。
void setSource(Source source) {
  searchSonglistActions.setSource(source);
}

/// 设置歌单搜索词。
void setSearchText(String text) {
  searchSonglistActions.setSearchText(text);
}

List<ListInfoItem> _setListInfo(dynamic result, int page, String text) {
  return searchSonglistActions.setListInfo(result, page, text);
}

/// 清空某来源的歌单搜索结果。
void clearListInfo(Source source) {
  searchSonglistActions.clearListInfo(source);
}

/// 搜索歌单。
///
/// [sourceId] 为 `all` 时并发搜索各平台后合并，跳过页码已超过该平台最大页数的平台，单个平台失败按空结果处理。
/// 已有相同 页码+来源+关键词 的结果时直接返回；结果返回时条件已变化则丢弃并返回空列表。
Future<List<ListInfoItem>> search(
  String text,
  int page,
  dynamic sourceId,
) async {
  final sourceKey = legacyString(sourceId);
  final listInfo = searchSonglistState.listInfos[sourceKey];
  if (listInfo == null) throw ArgumentError('Unknown search source');
  final key = '${page}__${sourceKey}__$text';
  if (listInfo.key == key && listInfo.list.isNotEmpty) return listInfo.list;
  if (legacyJsonEqual(sourceId, 'all')) {
    listInfo.key = key;
    final task = <Future<SearchResult>>[];
    for (final source in searchSonglistState.sources) {
      if (source == 'all' ||
          (page > 1 &&
              page >
                  searchNumber(
                    searchRead(searchSonglistState.maxPages, source),
                  ))) {
        continue;
      }
      final api = musicSdk[source]?.songList;
      task.add(
        (api != null
                ? api.search(
                    text,
                    page,
                    searchSonglistState.listInfos['all']!.limit,
                  )
                : Future<SearchResult>.error(
                    Exception('source not found: $source'),
                  ))
            .catchError((Object error) {
              print(error);
              return <String, dynamic>{
                'list': <dynamic>[],
                'total': 0,
                'limit': searchSonglistState.listInfos['all']!.limit,
                'source': source,
              };
            }),
      );
    }
    final results = await Future.wait(task);
    if (key != listInfo.key) return [];
    setSearchText(text);
    setSource(sourceKey);
    return _setListInfo(results, page, text);
  } else {
    if (listInfo.key == key && listInfo.list.isNotEmpty) return listInfo.list;
    listInfo.key = key;
    try {
      final api = musicSdk[sourceKey]?.songList;
      if (api == null) throw Exception('source not found: $sourceId');
      final data = await api.search(text, page, listInfo.limit);
      if (key != listInfo.key) return [];
      return _setListInfo(data, page, text);
    } catch (err) {
      if (listInfo.list.isNotEmpty && page == 1) clearListInfo(sourceKey);
      rethrow;
    }
  }
}
