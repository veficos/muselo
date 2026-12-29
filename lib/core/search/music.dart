// ignore_for_file: avoid_print
import '../../store/search/music/action.dart';
import '../../store/search/music/state.dart';
import '../../utils/legacy_string.dart';
import '../../utils/music_sdk/api_source.dart' show audioApiSources;
import '../../utils/music_sdk/index.dart' show musicSdk;

export '../../store/search/music/action.dart' show SearchResult;
export '../../store/search/music/state.dart' show Source, searchMusicState;

/// 设置当前搜索来源。
void setSource(Source source) {
  searchMusicActions.setSource(source);
}

/// 设置搜索词。
void setSearchText(String text) {
  searchMusicActions.setSearchText(text);
}

/// 把搜索结果写入对应来源的列表状态并返回歌曲列表。
List<Map<String, dynamic>> setListInfo(dynamic result, int page, String text) {
  return searchMusicActions.setListInfo(result, page, text);
}

/// 清空某来源的搜索结果。
void clearListInfo(Source source) {
  searchMusicActions.clearListInfo(source);
}

/// 搜索歌曲，返回新格式的在线歌曲列表。
///
/// [sourceId] 为 `all` 时并发搜索各平台后合并（单个平台失败按空结果处理）。同一来源同一页同一关键词已有结果时
/// 直接返回；结果返回时关键词或页码已变化则丢弃并返回空列表。单平台第一页搜索失败时清空旧结果后抛出。
Future<List<Map<String, dynamic>>> search(
  String text,
  int page,
  dynamic sourceId,
) async {
  final sourceKey = legacyString(sourceId);
  final listInfo = searchMusicState.listInfos[sourceKey];
  if (text.isEmpty) return [];
  if (listInfo == null) throw ArgumentError('Unknown search source');
  final key = '${page}__$text';
  if (legacyJsonEqual(sourceId, 'all')) {
    listInfo.key = key;
    final task = <Future<SearchResult>>[];
    for (final source in searchMusicState.sources) {
      // 聚合搜索不含由音频源负责播放的平台（哔哩哔哩与各有声书平台）：视频与有声书结果会混进歌曲里（可单独选它们搜索）
      if (source == 'all' || audioApiSources.contains(source)) continue;
      final api = musicSdk[source]?.musicSearch;
      task.add(
        (api != null
                ? api.search(
                    text,
                    page,
                    searchMusicState.listInfos['all']!.limit,
                  )
                : Future<SearchResult>.error(
                    Exception('source not found: $source'),
                  ))
            .catchError((Object error) {
              print(error);
              return <String, dynamic>{
                'allPage': 1,
                'limit': 30,
                'list': <dynamic>[],
                'source': source,
                'total': 0,
              };
            }),
      );
    }
    final results = await Future.wait(task);
    if (key != listInfo.key) return [];
    setSearchText(text);
    setSource(sourceKey);
    return setListInfo(results, page, text);
  } else {
    if (listInfo.key == key && listInfo.list.isNotEmpty) return listInfo.list;
    listInfo.key = key;
    try {
      final api = musicSdk[sourceKey]?.musicSearch;
      if (api == null) throw Exception('source not found: $sourceId');
      final data = await api.search(text, page, listInfo.limit);
      if (key != listInfo.key) return [];
      return setListInfo(data, page, text);
    } catch (err) {
      if (listInfo.list.isNotEmpty && page == 1) clearListInfo(sourceKey);
      rethrow;
    }
  }
}
