import 'package:flutter/widgets.dart';

import '../../../../core/search/songlist.dart';
import '../song_list/components/songlist/index.dart';
import '../../../../utils/frame.dart';
import '../../../../utils/legacy_string.dart';
import '../../../../utils/log.dart' show log;
import '../../../../store/search/response_values.dart';

/// 歌单搜索结果列表：首次加载、下拉刷新与分页加载。
class SearchSonglistList extends StatefulWidget {
  const SearchSonglistList({super.key});
  @override
  State<SearchSonglistList> createState() => SearchSonglistListState();
}

class SearchSonglistListState extends State<SearchSonglistList> {
  final _listKey = GlobalKey<SonglistState>();
  String _text = '';
  dynamic _source = 'kw';

  /// 搜索序号，每次搜索递增。换关键词、来源或类型后旧请求的结果和错误一律丢弃，
  /// 避免晚到的旧响应把当前结果换成别的来源、清空或标成加载失败。加载更多沿用当前序号。
  int _seq = 0;
  bool _stale(int seq) => !mounted || seq != _seq;

  /// 计算加载后的列表状态。本页没带来新条目（如听友FM搜不到时返回空列表）或已到最后一页时为 'end'，
  /// 否则列表滚到底会以 'idle' 状态反复请求同一页，加载圈一直转。
  /// 聚合搜索取各平台最大页数中的最大值；页数未知时视为无限。[before] 为加载前的条目数。
  String _statusOf(int page, [int before = 0]) {
    final source = legacyString(searchSonglistState.source);
    final info = searchSonglistState.listInfos[source];
    if (info == null || info.list.length <= before) return 'end';
    final num maxPage;
    if (source == 'all') {
      final pages = searchSonglistState.sources.where((s) => s != 'all')
          .map((s) => searchNumber(searchRead(searchSonglistState.maxPages, s)));
      maxPage = pages.any((p) => p.isNaN) ? double.infinity : searchMax([0, ...pages]);
    } else {
      final total = searchNumber(info.total), limit = searchNumber(info.limit);
      maxPage = total.isNaN || total <= 0 || limit.isNaN || limit <= 0 ? double.infinity : (total / limit).ceil();
    }
    return page >= maxPage ? 'end' : 'idle';
  }

  /// 搜索歌单 [text]；关键词和来源都与上次相同且有缓存结果时直接复用。
  Future<void> loadList(String text, dynamic source) async {
    final seq = ++_seq;
    // 换来源或关键词后，加载更多和重试都要用这次的来源与关键词（复用缓存结果时也一样）
    _text = text;
    _source = source;
    _listKey.currentState?.setList([], legacyJsonEqual(source, 'all'));
    final info = searchSonglistState.listInfos[searchSonglistState.source];
    if (searchSonglistState.searchText == text &&
        legacyJsonEqual(searchSonglistState.source, source) &&
        info != null &&
        info.list.isNotEmpty) {
      requestAnimationFrame(() {
        if (_stale(seq)) return;
        _listKey.currentState?.setList(info.list, legacyJsonEqual(source, 'all'));
        // 不能把上一个来源留下的「加载失败」等状态带到这份结果上
        _listKey.currentState?.setStatus(_statusOf(info.page));
      });
    } else {
      _listKey.currentState?.setStatus('loading');
      const page = 1;
      try {
        final list = await search(text, page, source);
        if (_stale(seq)) return;
        requestAnimationFrame(() {
          if (_stale(seq)) return;
          _listKey.currentState?.setList(list, legacyJsonEqual(source, 'all'));
          _listKey.currentState?.setStatus(_statusOf(page));
        });
      } catch (e) {
        _logError(source, page, e);
        if (!_stale(seq)) _listKey.currentState?.setStatus('error');
      }
    }
  }

  /// 把搜索失败原因写入日志（列表里只显示「加载失败」）。
  void _logError(dynamic source, int page, Object e) =>
      log.warn('[搜索] 歌单 ${legacyString(source)} 第 $page 页失败: $e');

  Future<void> _handleRefresh() async {
    const page = 1;
    final seq = ++_seq;
    _listKey.currentState?.setStatus('refreshing');
    try {
      final list = await search(_text, page, _source);
      if (_stale(seq)) return;
      _listKey.currentState?.setList(list, legacyJsonEqual(_source, 'all'));
      _listKey.currentState?.setStatus(_statusOf(page));
    } catch (e) {
      _logError(_source, page, e);
      if (!_stale(seq)) _listKey.currentState?.setStatus('error');
    }
  }

  void _handleLoadMore() {
    final seq = _seq;
    _listKey.currentState?.setStatus('loading');
    final info = searchSonglistState.listInfos[legacyString(_source)]!;
    final page = info.list.isNotEmpty ? info.page + 1 : 1;
    final before = page > 1 ? info.list.length : 0;
    search(_text, page, _source)
        .then((list) {
          if (_stale(seq)) return;
          _listKey.currentState?.setList(list, legacyJsonEqual(_source, 'all'));
          _listKey.currentState?.setStatus(_statusOf(page, before));
        })
        .catchError((Object e) {
          _logError(_source, page, e);
          if (!_stale(seq)) _listKey.currentState?.setStatus('error');
        });
  }

  @override
  Widget build(BuildContext context) => Songlist(
    key: _listKey,
    onRefresh: _handleRefresh,
    onLoadMore: _handleLoadMore,
  );
}
