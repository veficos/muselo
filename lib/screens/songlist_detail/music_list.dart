import 'package:flutter/widgets.dart';

import '../../components/online_list/index.dart';
import '../../core/songlist.dart';
import 'header.dart';
import 'list_action.dart';
import 'state.dart';
import '../../utils/frame.dart';
import '../../utils/legacy_undefined.dart' show legacyNullish;

class SonglistDetailMusicList extends StatefulWidget {
  final String componentId;

  /// 多选时的底部工具栏（取代迷你播放器），由页面渲染。
  final ValueNotifier<Widget?> toolbarHost;
  const SonglistDetailMusicList({super.key, required this.componentId, required this.toolbarHost});
  @override
  State<SonglistDetailMusicList> createState() => SonglistDetailMusicListState();
}

class SonglistDetailMusicListState extends State<SonglistDetailMusicList> {
  final _listKey = GlobalKey<OnlineListState>();
  final _headerKey = GlobalKey<SonglistDetailHeaderState>();
  late final Widget _header = SonglistDetailHeader(
    key: _headerKey,
    componentId: widget.componentId,
    onSelect: () => _listKey.currentState?.enterSelectMode(),
  );

  /// 每次加载递增。歌单详情状态是全局共享的：旧歌单或被下拉刷新取代的请求晚到时，
  /// 不能再写入或清空当前歌单，否则后续分页会用错歌单 id、列表停在加载失败。
  int _seq = 0;
  bool _stale(int seq) => !mounted || seq != _seq;

  String _status(int page) => songlistState.listDetailInfo.maxPage <= page ? 'end' : 'idle';
  void _onError(int page) {
    if (songlistState.listDetailInfo.list.isNotEmpty && page == 1) clearListDetail();
    _listKey.currentState?.setStatus('error');
  }

  void _setHeaderInfo(Map<String, dynamic> info) {
    final d = songlistState.listDetailInfo.info;
    final img = legacyNullish(info['img']) ? d['img'] : info['img'];
    String s(dynamic v) => v?.toString() ?? '';
    final name = s(info['name']).isNotEmpty ? s(info['name']) : s(d['name']);
    final desc = s(d['desc']).isNotEmpty ? s(d['desc']) : s(info['desc']);
    _headerKey.currentState?.setInfo(DetailInfo(
      name: name,
      desc: desc,
      playCount: s(info['play_count'] ?? d['play_count']),
      imgUrl: legacyNullish(img) ? null : img.toString(),
    ));
  }

  Future<void> loadList(String source, String id) async {
    final seq = ++_seq;
    final info = useListInfo(context);
    clearListDetail();
    final detail = songlistState.listDetailInfo;
    _listKey.currentState?.setList([]);
    if (detail.id == id && detail.source == source && detail.list.isNotEmpty) {
      requestAnimationFrame(() {
        if (_stale(seq)) return;
        _listKey.currentState?.setList(detail.list);
        _setHeaderInfo(info);
      });
    } else {
      _listKey.currentState?.setStatus('loading');
      const page = 1;
      setListDetailInfo(info['source'].toString(), info['id'].toString());
      _setHeaderInfo(info);
      try {
        final listDetail = await getListDetail(id, source, page);
        // 分页缓存被刷新替换时 getListDetail 返回的不是 Map，结果已作废。
        if (_stale(seq) || listDetail is! Map<String, dynamic>) return;
        final result = setListDetail(listDetail, id, page);
        requestAnimationFrame(() {
          if (_stale(seq)) return;
          _setHeaderInfo(info);
          _listKey.currentState?.setList(result.list);
          _listKey.currentState?.setStatus(_status(page));
        });
      } catch (_) {
        if (!_stale(seq)) _onError(page);
      }
    }
  }

  void _handlePlayList(int index) {
    final d = songlistState.listDetailInfo;
    handlePlay(d.id, d.source, d.list, index);
  }

  Future<void> _handleRefresh() async {
    const page = 1;
    final seq = ++_seq;
    _listKey.currentState?.setStatus('refreshing');
    final d = songlistState.listDetailInfo;
    final (id, source) = (d.id, d.source);
    try {
      final listDetail = await getListDetail(id, source, page, true);
      if (_stale(seq) || listDetail is! Map<String, dynamic>) return;
      final result = setListDetail(listDetail, id, page);
      _listKey.currentState?.setList(result.list);
      _listKey.currentState?.setStatus(_status(page));
    } catch (_) {
      if (!_stale(seq)) _onError(page);
    }
  }

  void _handleLoadMore() {
    final seq = _seq;
    _listKey.currentState?.setStatus('loading');
    final d = songlistState.listDetailInfo;
    final page = d.list.isNotEmpty ? d.page + 1 : 1;
    final (id, source) = (d.id, d.source);
    getListDetail(id, source, page).then<void>((listDetail) {
      if (_stale(seq) || listDetail is! Map<String, dynamic>) return;
      final result = setListDetail(listDetail, id, page);
      _listKey.currentState?.setList(result.list, isAppend: true);
      _listKey.currentState?.setStatus(_status(page));
    }).catchError((_) {
      if (!_stale(seq)) _onError(page);
    });
  }

  @override
  Widget build(BuildContext context) => OnlineList(
        key: _listKey,
        onPlayList: _handlePlayList,
        onRefresh: _handleRefresh,
        onLoadMore: _handleLoadMore,
        listHeader: _header,
        toolbarHost: widget.toolbarHost,
        underStatusBar: true,
      );
}
