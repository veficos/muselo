import 'package:flutter/widgets.dart';

import '../../../../components/online_list/index.dart';
import '../../components/bottom_chrome.dart' show homeBottomToolbar;
import '../../../../core/search/music.dart';
import '../../../../core/search/music_history.dart' show addSearchMusicHistory;
import '../../../../utils/frame.dart';
import '../../../../utils/legacy_string.dart';
import '../../../../utils/log.dart' show log;
import '../../../../store/search/response_values.dart';

/// 歌曲搜索结果列表：首次加载、下拉刷新与分页加载；播放过的歌会记入「搜索过的歌曲」。
class SearchMusicList extends StatefulWidget {
  const SearchMusicList({super.key});
  @override
  State<SearchMusicList> createState() => SearchMusicListState();
}

class SearchMusicListState extends State<SearchMusicList> {
  final _listKey = GlobalKey<OnlineListState>();
  String _text = '';
  dynamic _source = 'kw';

  /// 搜索序号，每次搜索递增。换关键词、来源或类型后旧请求的结果和错误一律丢弃，
  /// 避免晚到的旧响应把当前结果换成别的来源、清空或标成加载失败。加载更多沿用当前序号。
  int _seq = 0;
  bool _stale(int seq) => !mounted || seq != _seq;

  /// 搜索 [text]；[source] 为 'all' 时聚合搜索并在每行显示来源。关键词和来源都与上次相同且有缓存结果时直接复用。
  Future<void> loadList(String text, dynamic source) async {
    final seq = ++_seq;
    // 换来源或关键词后，加载更多和重试都要用这次的来源与关键词（复用缓存结果时也一样）
    _text = text;
    _source = source;
    _listKey.currentState?.setList(
      [],
      isAppend: false,
      showSource: legacyJsonEqual(source, 'all'),
    );
    final info = searchMusicState.listInfos[searchMusicState.source];
    if (searchMusicState.searchText == text &&
        legacyJsonEqual(searchMusicState.source, source) &&
        info != null &&
        info.list.isNotEmpty) {
      requestAnimationFrame(() {
        if (_stale(seq)) return;
        _listKey.currentState?.setList(
          info.list,
          isAppend: false,
          showSource: legacyJsonEqual(source, 'all'),
        );
        // 不能把上一个来源留下的「加载失败」等状态带到这份结果上
        _listKey.currentState?.setStatus(searchNumber(info.maxPage) <= info.page ? 'end' : 'idle');
      });
    } else {
      _listKey.currentState?.setStatus('loading');
      const page = 1;
      try {
        final list = await search(text, page, source);
        if (_stale(seq)) return;
        requestAnimationFrame(() {
          if (_stale(seq)) return;
          _listKey.currentState?.setList(
            list,
            isAppend: false,
            showSource: legacyJsonEqual(source, 'all'),
          );
          _listKey.currentState?.setStatus(
            searchNumber(
                      searchMusicState
                          .listInfos[searchMusicState.source]!
                          .maxPage,
                    ) <=
                    page
                ? 'end'
                : 'idle',
          );
        });
      } catch (e) {
        _logError(source, page, e);
        if (!_stale(seq)) _listKey.currentState?.setStatus('error');
      }
    }
  }

  /// 把搜索失败原因写入日志（列表里只显示「加载失败」）。
  void _logError(dynamic source, int page, Object e) =>
      log.warn('[搜索] 歌曲 ${legacyString(source)} 第 $page 页失败: $e');

  Future<void> _handleRefresh() async {
    const page = 1;
    final seq = ++_seq;
    _listKey.currentState?.setStatus('refreshing');
    try {
      final list = await search(_text, page, _source);
      if (_stale(seq)) return;
      _listKey.currentState?.setList(
        list,
        isAppend: false,
        showSource: legacyJsonEqual(_source, 'all'),
      );
      _listKey.currentState?.setStatus(
        searchNumber(
                  searchMusicState.listInfos[legacyString(_source)]!.maxPage,
                ) <=
                page
            ? 'end'
            : 'idle',
      );
    } catch (e) {
      _logError(_source, page, e);
      if (!_stale(seq)) _listKey.currentState?.setStatus('error');
    }
  }

  void _handleLoadMore() {
    final seq = _seq;
    _listKey.currentState?.setStatus('loading');
    final info = searchMusicState.listInfos[legacyString(_source)]!;
    final page = info.list.isNotEmpty ? info.page + 1 : 1;
    search(_text, page, _source)
        .then((list) {
          if (_stale(seq)) return;
          _listKey.currentState?.setList(
            list,
            isAppend: true,
            showSource: legacyJsonEqual(_source, 'all'),
          );
          _listKey.currentState?.setStatus(
            searchNumber(info.maxPage) <= page ? 'end' : 'idle',
          );
        })
        .catchError((Object e) {
          _logError(_source, page, e);
          if (!_stale(seq)) _listKey.currentState?.setStatus('error');
        });
  }

  @override
  Widget build(BuildContext context) => OnlineList(
    key: _listKey,
    onRefresh: _handleRefresh,
    onLoadMore: _handleLoadMore,
    checkHomePagerIdle: true,
    toolbarHost: homeBottomToolbar,
    onPlayed: addSearchMusicHistory,
  );
}
