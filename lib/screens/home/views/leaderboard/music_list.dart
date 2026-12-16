import 'package:flutter/widgets.dart';

import '../../../../components/online_list/index.dart';
import '../../components/bottom_chrome.dart' show homeBottomToolbar;
import '../../../../core/leaderboard.dart';
import 'list_action.dart';
import '../../../../utils/frame.dart';

class LeaderboardMusicList extends StatefulWidget {
  const LeaderboardMusicList({super.key});
  @override
  State<LeaderboardMusicList> createState() => LeaderboardMusicListState();
}

class LeaderboardMusicListState extends State<LeaderboardMusicList> {
  final _listKey = GlobalKey<OnlineListState>();

  String _status(int page) => leaderboardState.listDetailInfo.maxPage <= page ? 'end' : 'idle';
  void _onError(int page) {
    if (leaderboardState.listDetailInfo.list.isNotEmpty && page == 1) clearListDetail();
    _listKey.currentState?.setStatus('error');
  }

  Future<void> loadList(String source, String id) async {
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
        final result = setListDetail(detail, id, page);
        if (!mounted) return;
        requestAnimationFrame(() {
          _listKey.currentState?.setList(result.list);
          _listKey.currentState?.setStatus(_status(page));
        });
      } catch (_) {
        _onError(page);
      }
    }
  }

  /// 顶栏「⋯ › 选择歌曲」
  void enterSelectMode() => _listKey.currentState?.enterSelectMode();

  void _handlePlayList(int index) {
    final info = leaderboardState.listDetailInfo;
    handlePlay(info.id, info.list, index);
  }

  Future<void> _handleRefresh() async {
    const page = 1;
    _listKey.currentState?.setStatus('refreshing');
    final id = leaderboardState.listDetailInfo.id;
    try {
      final detail = await getListDetail(id, page, true);
      final result = setListDetail(detail, leaderboardState.listDetailInfo.id, page);
      if (!mounted) return;
      _listKey.currentState?.setList(result.list);
      _listKey.currentState?.setStatus(_status(page));
    } catch (_) {
      _onError(page);
    }
  }

  void _handleLoadMore() {
    _listKey.currentState?.setStatus('loading');
    final info = leaderboardState.listDetailInfo;
    final page = info.list.isNotEmpty ? info.page + 1 : 1;
    getListDetail(info.id, page).then<void>((detail) {
      final result = setListDetail(detail, info.id, page);
      if (!mounted) return;
      _listKey.currentState?.setList(result.list, isAppend: true);
      _listKey.currentState?.setStatus(_status(page));
    }).catchError((_) => _onError(page));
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
        // 排行榜看的是名次和歌名，时长只会挤占歌名的宽度
        showInterval: false,
        toolbarHost: homeBottomToolbar,
      );
}
