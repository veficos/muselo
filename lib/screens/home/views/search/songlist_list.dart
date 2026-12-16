import 'package:flutter/widgets.dart';

import '../../../../core/search/songlist.dart';
import '../song_list/components/songlist/index.dart';
import '../../../../utils/frame.dart';
import '../../../../utils/legacy_string.dart';
import '../../../../store/search/response_values.dart';

class SearchSonglistList extends StatefulWidget {
  const SearchSonglistList({super.key});
  @override
  State<SearchSonglistList> createState() => SearchSonglistListState();
}

class SearchSonglistListState extends State<SearchSonglistList> {
  final _listKey = GlobalKey<SonglistState>();
  String _text = '';
  dynamic _source = 'kw';

  /// 每次搜索递增；换关键词、来源或类型后，旧请求的结果和错误一律丢弃，
  /// 避免晚到的旧响应把当前结果换成别的来源、清空或标成加载失败。
  int _seq = 0;
  bool _stale(int seq) => !mounted || seq != _seq;

  String _statusOf(int page) =>
      searchEqual(
        searchRead(searchSonglistState.maxPages, searchSonglistState.source),
        page,
      )
      ? 'end'
      : 'idle';

  Future<void> loadList(String text, dynamic source) async {
    final seq = ++_seq;
    _listKey.currentState?.setList([], legacyJsonEqual(source, 'all'));
    final info = searchSonglistState.listInfos[searchSonglistState.source];
    if (searchSonglistState.searchText == text &&
        legacyJsonEqual(searchSonglistState.source, source) &&
        info != null &&
        info.list.isNotEmpty) {
      requestAnimationFrame(() {
        if (_stale(seq)) return;
        _listKey.currentState?.setList(
          searchSonglistState.listInfos[searchSonglistState.source]!.list,
          legacyJsonEqual(source, 'all'),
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
          _listKey.currentState?.setList(list, legacyJsonEqual(source, 'all'));
          _listKey.currentState?.setStatus(_statusOf(page));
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
      _listKey.currentState?.setList(list, legacyJsonEqual(_source, 'all'));
      _listKey.currentState?.setStatus(_statusOf(page));
    } catch (_) {
      if (!_stale(seq)) _listKey.currentState?.setStatus('error');
    }
  }

  void _handleLoadMore() {
    final seq = _seq;
    _listKey.currentState?.setStatus('loading');
    final info = searchSonglistState.listInfos[legacyString(_source)]!;
    final page = info.list.isNotEmpty ? info.page + 1 : 1;
    search(_text, page, _source)
        .then((list) {
          if (_stale(seq)) return;
          _listKey.currentState?.setList(list, legacyJsonEqual(_source, 'all'));
          _listKey.currentState?.setStatus(_statusOf(page));
        })
        .catchError((_) {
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
