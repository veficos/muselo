import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/popup.dart';
import '../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../components/source_selector.dart' show SourceNameTypeBuilder;
import '../../../../../components/glass/glass.dart';
import '../../../../../core/leaderboard.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../utils/data.dart';
import '../../../../../utils/frame.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../boards_list/list.dart';
import '../boards_list/list_menu.dart';
import '../list_action.dart';
import '../music_list.dart';
import 'header_bar/index.dart';

/// 竖屏排行榜：顶部榜单名与平台选择，下面是歌曲列表；「全部榜单」以弹层显示。
///
/// 打开时恢复上次的平台与榜单；切换榜单后保存为新的设置。弹层在首次打开时才挂载。
class LeaderboardVertical extends StatefulWidget {
  const LeaderboardVertical({super.key});
  @override
  State<LeaderboardVertical> createState() => _LeaderboardVerticalState();
}

class _LeaderboardVerticalState extends State<LeaderboardVertical> {
  final _musicListKey = GlobalKey<LeaderboardMusicListState>();
  final _headerBarKey = GlobalKey<LeaderboardHeaderBarState>();
  final _popupKey = GlobalKey<MuseloPopupState>();
  final _boardsKey = GlobalKey<BoardsListViewState>();
  bool _sheetMounted = false;
  String _source = 'kw';
  String _boardId = '';
  List<Map<String, dynamic>> _boards = [];
  final _edge = ScrollEdgeController();

  @override
  void dispose() {
    _edge.dispose();
    super.dispose();
  }

  String _nameOf(String id) => _boards.where((l) => l['id'].toString() == id).firstOrNull?['name']?.toString() ?? '';

  void _setBoards(List<Map<String, dynamic>> list, String activeId) {
    setState(() {
      _boards = list;
      _boardId = activeId;
    });
    _headerBarKey.currentState?.setBound(_source, activeId, _nameOf(activeId));
  }

  void _loadBoard(String source, String id) {
    if (mounted) setState(() => _boardId = id);
    _musicListKey.currentState?.loadList(source, id);
    saveLeaderboardSetting({'source': source, 'boardId': id});
  }

  void _openSheet() {
    if (_sheetMounted) {
      _popupKey.currentState?.setVisible(true);
      return;
    }
    setState(() => _sheetMounted = true);
    requestAnimationFrameWhenMounted(_popupKey, () => _popupKey.currentState?.setVisible(true));
  }

  void _onBoundChange(String id) {
    _popupKey.currentState?.setVisible(false);
    if (id == _boardId) return;
    _headerBarKey.currentState?.setBound(_source, id, _nameOf(id));
    requestAnimationFrame(() => _loadBoard(_source, id));
  }

  // 切换平台：立刻清掉旧平台的歌曲、换上新平台的标签，再取榜单列表并打开第一个榜单。
  void _onSourceChange(String source) {
    _source = source;
    setState(() {
      _boards = [];
      _boardId = '';
    });
    _headerBarKey.currentState?.setBound(source, '', '');
    _musicListKey.currentState?.showLoading();
    _loadBoards(source, '');
  }

  // 取 [source] 的榜单列表。[activeId] 为空或已不在列表里时打开第一个榜单。
  // 取榜单失败（网络等原因）且还没有榜单可显示时，把歌曲列表置为加载失败，轻点重试会再取一次。
  void _loadBoards(String source, String activeId) {
    getBoardsList(source).then((list) {
      if (!mounted || _source != source) return;
      final keep = activeId.isNotEmpty && list.any((b) => b['id'].toString() == activeId);
      final id = keep ? activeId : (list.isEmpty ? '' : list.first['id'].toString());
      _setBoards(list, id);
      if (id.isEmpty) {
        _musicListKey.currentState?.showError();
      } else if (!keep) {
        _loadBoard(source, id);
      }
    }).catchError((Object _) {
      if (!mounted || _source != source) return;
      if (_boardId.isEmpty) _musicListKey.currentState?.showError();
    });
  }

  void _reloadBoards() {
    _musicListKey.currentState?.showLoading();
    _loadBoards(_source, _boardId);
  }

  // 长按「全部榜单」里的某个榜单：弹出带预览的上下文菜单（播放、收藏为列表）。
  void _showBoardMenu(String id, String name, Rect? rect) => showBoardMenu(
        context,
        BoardSelectInfo(id, name),
        anchor: rect,
        preview: rect == null ? null : BoardMenuPreview(name: name, width: rect.width),
        onPlay: (info) => playBoard(info.listId),
        onCollect: (info) => handleCollect(info.listId, info.name, _source),
      );

  // 顶栏「⋯」菜单：「全部榜单」「选择歌曲」。播放和收藏为列表已经是旁边的 ▶ 与 ♡ 按钮，不在这里重复。
  Future<void> _showHeaderMenu(Rect? anchor) async {
    final id = await showIosPullDownMenu<String>(
      context: context,
      anchor: anchor,
      sections: [
        IosMenuSection([IosMenuItem('boards', context.t('leaderboard_all_boards'), icon: CupertinoIcons.list_bullet)]),
        IosMenuSection([
          IosMenuItem('select', context.t('list_select_title'), icon: CupertinoIcons.checkmark_circle),
        ]),
      ],
    );
    if (!mounted) return;
    switch (id) {
      case 'boards':
        _openSheet();
      case 'select':
        _musicListKey.currentState?.enterSelectMode();
    }
  }

  @override
  void initState() {
    super.initState();
    resolveLeaderboardSetting().then((setting) {
      if (!mounted || setting == null) return;
      final (:source, :boardId) = setting;
      _source = source;
      _boardId = boardId;
      // 先把平台标签显示出来，这样榜单列表取不到时也能换别的平台。
      _headerBarKey.currentState?.setBound(source, boardId, '');
      if (boardId.isNotEmpty) _musicListKey.currentState?.loadList(source, boardId);
      _loadBoards(source, boardId);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned.fill(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ScrollEdgeHeader(controller: _edge, child: LeaderboardHeaderBar(
            key: _headerBarKey,
            onShowBound: _openSheet,
            onSourceChange: _onSourceChange,
            onPlay: () {
              if (_boardId.isNotEmpty) playBoard(_boardId);
            },
            onCollect: () {
              if (_boardId.isNotEmpty) handleCollect(_boardId, _nameOf(_boardId), _source);
            },
            onMore: _showHeaderMenu,
          )),
          Expanded(child: ScrollEdgeBody(controller: _edge, child: LeaderboardMusicList(key: _musicListKey, onReloadBoards: _reloadBoards))),
        ]),
      ),
      if (_sheetMounted)
        // 标题带上平台名：平台胶囊在面板外，被面板挡住后看不出是哪个平台的榜单。
        SourceNameTypeBuilder(builder: (context, nameType) => MuseloPopup(
          key: _popupKey,
          title: '${context.t('source_${nameType}_$_source')} · ${context.t('leaderboard_all_boards')}',
          maxWidth: scaleSizeW(560),
          tintAmount: 0.95,
          child: BoardsListView(
            key: _boardsKey,
            style: BoardsListStyle.sheet,
            initialList: _boards,
            initialActiveId: _boardId,
            onBoundChange: _onBoundChange,
            onShowMenu: _showBoardMenu,
          ),
        )),
    ]);
  }
}
