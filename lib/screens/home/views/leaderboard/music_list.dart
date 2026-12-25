import 'package:flutter/widgets.dart';

import '../../../../components/online_list/index.dart';
import '../../components/bottom_chrome.dart' show homeBottomToolbar;
import '../../../../core/leaderboard.dart';
import 'list_action.dart';
import '../../../../utils/frame.dart';

/// 排行榜的歌曲列表：按页加载所选榜单，支持下拉刷新、加载更多和多选。
///
/// 父组件通过 [LeaderboardMusicListState] 的方法驱动加载与状态切换。
class LeaderboardMusicList extends StatefulWidget {
  /// 还没有选中榜单（取榜单列表失败）时，下拉刷新或轻点「重试」会调用它重新取榜单。
  final VoidCallback? onReloadBoards;
  const LeaderboardMusicList({super.key, this.onReloadBoards});
  @override
  State<LeaderboardMusicList> createState() => LeaderboardMusicListState();
}

class LeaderboardMusicListState extends State<LeaderboardMusicList> {
  final _listKey = GlobalKey<OnlineListState>();

  // 请求序号，切换榜单或平台时加一，晚到的旧请求结果（成功或失败）一律丢弃。
  // 否则慢的平台（如咪咕）在用户切到别的平台后才返回，会把旧平台的歌曲显示在新平台下。
  int _req = 0;

  String _status(int page) => leaderboardState.listDetailInfo.maxPage <= page ? 'end' : 'idle';
  void _onError(int page) {
    if (leaderboardState.listDetailInfo.list.isNotEmpty && page == 1) clearListDetail();
    _listKey.currentState?.setStatus('error');
  }

  /// 切换平台、还在取榜单列表时调用：清掉旧平台的歌曲并显示加载中。
  void showLoading() {
    _req++;
    clearListDetail();
    _listKey.currentState?.setList([]);
    _listKey.currentState?.setStatus('loading');
  }

  /// 取榜单列表失败、没有可加载的榜单时调用：显示加载失败，轻点重试会调用 [LeaderboardMusicList.onReloadBoards]。
  void showError() {
    _req++;
    clearListDetail();
    _listKey.currentState?.setList([]);
    _listKey.currentState?.setStatus('error');
  }

  /// 加载榜单的第一页；正是已缓存的同一榜单时直接显示缓存。
  Future<void> loadList(String source, String id) async {
    final req = ++_req;
    final info = leaderboardState.listDetailInfo;
    _listKey.currentState?.setList([]);
    if (info.id == id && info.source == source && info.list.isNotEmpty) {
      requestAnimationFrameWhenMounted(_listKey, () => _listKey.currentState?.setList(info.list));
    } else {
      _listKey.currentState?.setStatus('loading');
      const page = 1;
      setListDetailInfo(id);
      try {
        final detail = await getListDetail(id, page);
        if (req != _req || !mounted) return;
        final result = setListDetail(detail, id, page);
        requestAnimationFrame(() {
          if (req != _req) return;
          _listKey.currentState?.setList(result.list);
          _listKey.currentState?.setStatus(_status(page));
        });
      } catch (_) {
        if (req == _req) _onError(page);
      }
    }
  }

  /// 进入多选模式，对应顶栏「⋯ › 选择歌曲」。
  void enterSelectMode() => _listKey.currentState?.enterSelectMode();

  void _handlePlayList(int index) {
    final info = leaderboardState.listDetailInfo;
    handlePlay(info.id, info.list, index);
  }

  Future<void> _handleRefresh() async {
    const page = 1;
    final id = leaderboardState.listDetailInfo.id;
    if (id.isEmpty) {
      widget.onReloadBoards?.call();
      return;
    }
    final req = ++_req;
    _listKey.currentState?.setStatus('refreshing');
    try {
      final detail = await getListDetail(id, page, true);
      if (req != _req || !mounted) return;
      final result = setListDetail(detail, id, page);
      _listKey.currentState?.setList(result.list);
      _listKey.currentState?.setStatus(_status(page));
    } catch (_) {
      if (req == _req) _onError(page);
    }
  }

  void _handleLoadMore() {
    final info = leaderboardState.listDetailInfo;
    // 还没有榜单（取榜单列表失败后点了重试），改为重新取榜单。
    if (info.id.isEmpty) {
      widget.onReloadBoards?.call();
      return;
    }
    final req = _req;
    _listKey.currentState?.setStatus('loading');
    final id = info.id;
    final page = info.list.isNotEmpty ? info.page + 1 : 1;
    getListDetail(id, page).then<void>((detail) {
      if (req != _req || !mounted) return;
      final result = setListDetail(detail, id, page);
      _listKey.currentState?.setList(result.list, isAppend: true);
      _listKey.currentState?.setStatus(_status(page));
    }).catchError((_) {
      if (req == _req) _onError(page);
    });
  }

  @override
  Widget build(BuildContext context) => OnlineList(
        key: _listKey,
        onPlayList: _handlePlayList,
        onRefresh: _handleRefresh,
        onLoadMore: _handleLoadMore,
        checkHomePagerIdle: true,
        rowType: 'medium',
        showRank: true,
        // 排行榜看的是名次和歌名，时长只会挤占歌名的宽度。
        showInterval: false,
        toolbarHost: homeBottomToolbar,
      );
}
