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

  void _onSourceChange(String source) {
    _source = source;
    getBoardsList(source).then((list) {
      if (!mounted || list.isEmpty) return;
      final id = list[0]['id'].toString();
      requestAnimationFrame(() {
        _setBoards(list, id);
        requestAnimationFrame(() => _loadBoard(source, id));
      });
    });
  }

  /// 长按全部榜单里的某个榜单：带预览的上下文菜单（播放、收藏为列表）。
  void _showBoardMenu(String id, String name, Rect? rect) => showBoardMenu(
        context,
        BoardSelectInfo(id, name),
        anchor: rect,
        preview: rect == null ? null : BoardMenuPreview(name: name, width: rect.width),
        onPlay: (info) => playBoard(info.listId),
        onCollect: (info) => handleCollect(info.listId, info.name, _source),
      );

  /// 顶栏「⋯」：〔全部榜单〕〔选择歌曲〕〔收藏为列表〕。播放已经是旁边的 ▶ 按钮，不在这里重复。
  Future<void> _showHeaderMenu(Rect? anchor) async {
    final id = await showIosPullDownMenu<String>(
      context: context,
      anchor: anchor,
      sections: [
        IosMenuSection([IosMenuItem('boards', context.t('leaderboard_all_boards'), icon: CupertinoIcons.list_bullet)]),
        IosMenuSection([
          IosMenuItem('select', context.t('list_select_title'), icon: CupertinoIcons.checkmark_circle),
          if (_boardId.isNotEmpty) IosMenuItem('collect', context.t('leaderboard_save_as_list'), icon: CupertinoIcons.folder_badge_plus),
        ]),
      ],
    );
    if (!mounted) return;
    switch (id) {
      case 'boards':
        _openSheet();
      case 'select':
        _musicListKey.currentState?.enterSelectMode();
      case 'collect':
        handleCollect(_boardId, _nameOf(_boardId), _source);
    }
  }

  @override
  void initState() {
    super.initState();
    getLeaderboardSetting().then((setting) {
      if (!mounted) return;
      final source = setting['source']?.toString() ?? 'kw';
      final boardId = setting['boardId']?.toString() ?? '';
      _source = source;
      _boardId = boardId;
      getBoardsList(source).then((list) {
        if (mounted) _setBoards(list, boardId);
      });
      _musicListKey.currentState?.loadList(source, boardId);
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
            onMore: _showHeaderMenu,
          )),
          Expanded(child: ScrollEdgeBody(controller: _edge, child: LeaderboardMusicList(key: _musicListKey))),
        ]),
      ),
      if (_sheetMounted)
        // 标题带上来源：来源胶囊在面板外面，被面板挡住后看不出是哪个平台的榜单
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
