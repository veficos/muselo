import 'package:flutter/widgets.dart';

import '../../../../core/songlist.dart';
import 'components/songlist/index.dart';
import '../../../../utils/frame.dart';

/// 首页歌单网格的数据层：加载、下拉刷新与分页，结果写入 songlistState。
class SongListList extends StatefulWidget {
  const SongListList({super.key});
  @override
  State<SongListList> createState() => SongListListState();
}

class SongListListState extends State<SongListList> {
  final _listKey = GlobalKey<SonglistState>();

  /// 加载序号，每次加载递增。切换平台、排序或分类后旧请求的结果和错误一律丢弃，
  /// 避免晚到的旧响应覆盖、清空当前列表或把它标成加载失败。加载更多沿用当前序号。
  int _seq = 0;
  bool _stale(int seq) => !mounted || seq != _seq;

  String _status(int page) => songlistState.listInfo.maxPage <= page ? 'end' : 'idle';

  // 首页加载失败时清空旧列表，避免把上一个条件的结果当成当前结果。
  void _onError(int page) {
    if (songlistState.listInfo.list.isNotEmpty && page == 1) clearList();
    _listKey.currentState?.setStatus('error');
  }

  /// 按平台、排序、分类加载第一页；条件与已缓存的列表相同时直接复用。
  Future<void> loadList(String source, String sortId, String tagId) async {
    final seq = ++_seq;
    final listInfo = songlistState.listInfo;
    _listKey.currentState?.setList([]);
    if (listInfo.tagId == tagId && listInfo.sortId == sortId && listInfo.source == source && listInfo.list.isNotEmpty) {
      requestAnimationFrameWhenMounted(_listKey, () {
        if (!_stale(seq)) _listKey.currentState?.setList(listInfo.list);
      });
    } else {
      _listKey.currentState?.setStatus('loading');
      setListInfo(source, tagId, sortId);
      const page = 1;
      try {
        final info = await getList(source, tagId, sortId, page);
        if (_stale(seq)) return;
        final result = setList(info, tagId, sortId, page);
        requestAnimationFrame(() {
          if (_stale(seq)) return;
          _listKey.currentState?.setList(result.list);
          _listKey.currentState?.setStatus(_status(page));
        });
      } catch (_) {
        if (!_stale(seq)) _onError(page);
      }
    }
  }

  Future<void> _handleRefresh() async {
    const page = 1;
    final seq = ++_seq;
    _listKey.currentState?.setStatus('refreshing');
    final li = songlistState.listInfo;
    final (source, tagId, sortId) = (li.source, li.tagId, li.sortId);
    try {
      final info = await getList(source, tagId, sortId, page, true);
      if (_stale(seq)) return;
      final result = setList(info, tagId, sortId, page);
      _listKey.currentState?.setList(result.list);
      _listKey.currentState?.setStatus(_status(page));
    } catch (_) {
      if (!_stale(seq)) _onError(page);
    }
  }

  void _handleLoadMore() {
    final seq = _seq;
    _listKey.currentState?.setStatus('loading');
    final li = songlistState.listInfo;
    final page = li.list.isNotEmpty ? li.page + 1 : 1;
    final (source, tagId, sortId) = (li.source, li.tagId, li.sortId);
    getList(source, tagId, sortId, page).then<void>((info) {
      if (_stale(seq)) return;
      final result = setList(info, tagId, sortId, page);
      _listKey.currentState?.setList(result.list);
      _listKey.currentState?.setStatus(_status(page));
    }).catchError((_) {
      if (!_stale(seq)) _onError(page);
    });
  }

  @override
  Widget build(BuildContext context) => Songlist(key: _listKey, onRefresh: _handleRefresh, onLoadMore: _handleLoadMore);
}
