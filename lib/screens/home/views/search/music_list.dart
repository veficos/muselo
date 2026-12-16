import 'package:flutter/widgets.dart';

import '../../../../components/online_list/index.dart';
import '../../components/bottom_chrome.dart' show homeBottomToolbar;
import '../../../../core/search/music.dart';
import '../../../../utils/frame.dart';
import '../../../../utils/legacy_string.dart';
import '../../../../store/search/response_values.dart';

class SearchMusicList extends StatefulWidget {
  const SearchMusicList({super.key});
  @override
  State<SearchMusicList> createState() => SearchMusicListState();
}

class SearchMusicListState extends State<SearchMusicList> {
  final _listKey = GlobalKey<OnlineListState>();
  String _text = '';
  dynamic _source = 'kw';

  /// 每次搜索递增；换关键词、来源或类型后，旧请求的结果和错误一律丢弃，
  /// 避免晚到的旧响应把当前结果换成别的来源、清空或标成加载失败。
  int _seq = 0;
  bool _stale(int seq) => !mounted || seq != _seq;

  Future<void> loadList(String text, dynamic source) async {
    final seq = ++_seq;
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
          searchMusicState.listInfos[searchMusicState.source]!.list,
          isAppend: false,
          showSource: legacyJsonEqual(source, 'all'),
        );
      });
    } else {
      _listKey.currentState?.setStatus('loading');
      _text = text;
      _source = source;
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
      } catch (_) {
        if (!_stale(seq)) _listKey.currentState?.setStatus('error');
      }
    }
  }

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
    } catch (_) {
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
        .catchError((_) {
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
  );
}
