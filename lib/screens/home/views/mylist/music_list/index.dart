import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/glass/glass.dart';

import '../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../screens/home/components/bottom_chrome.dart' show homeBottomToolbar, HomeToolbar, HomeToolbarAction;
import '../../../../../components/metadata_edit_modal/index.dart';
import '../../../../../components/music_add_modal/index.dart';
import '../../../../../components/music_multi_add_modal/index.dart';
import '../../../../../components/music_toggle_sheet.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../models/types.dart';
import '../../../../../store/list/state.dart';
import '../../../../../screens/cloud_drive/actions.dart' show handleSongsDownload, handleUploadSongs;
import 'active_list.dart';
import '../../../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../../../components/ios/ios_tab_header.dart';
import 'list.dart';
import 'list_action.dart';
import 'list_menu.dart';
import 'list_music_search.dart';
import 'list_search_bar.dart';
import 'multiple_mode_bar.dart';
import 'music_position_modal.dart';

/// 收藏页的歌曲列表页：头部、歌曲列表，以及多选、列表内搜索和各种歌曲操作弹窗。
///
/// 手机上多选时用 [homeBottomToolbar] 把底部标签栏换成批量操作工具栏；PC 用 ⌘/Ctrl、Shift 单击高亮多选，
/// 右键弹出批量操作菜单。
class MusicList extends StatefulWidget {
  /// 返回收藏网格。
  final VoidCallback? onBack;

  /// 点右上角「⋯」时打开当前列表的菜单；[onSelectSongs] 是其中「选择」一项的回调，PC 上为 null。
  final void Function(Rect? anchor, VoidCallback? onSelectSongs) onShowListMenu;
  const MusicList({super.key, required this.onShowListMenu, this.onBack});
  @override
  State<MusicList> createState() => MusicListState();
}

class MusicListState extends State<MusicList> {
  final _selectedCount = ValueNotifier(0);
  final _moreKey = GlobalKey();
  SelectMode _selectMode = 'single';
  final _activeListKey = GlobalKey<ActiveListState>();
  final _listMusicSearchKey = GlobalKey<ListMusicSearchState>();
  final _listKey = GlobalKey<MusicListViewState>();
  final _multipleModeBarKey = GlobalKey<MultipleModeBarState>();
  final _listSearchBarKey = GlobalKey<ListSearchBarState>();
  final _musicAddKey = GlobalKey<MusicAddModalState>();
  final _musicMultiAddKey = GlobalKey<MusicMultiAddModalState>();
  final _musicPositionKey = GlobalKey<MusicPositionModalState>();
  final _metadataEditKey = GlobalKey<MetadataEditModalState>();
  final _listMenuKey = GlobalKey<MusicListMenuState>();
  final _musicToggleKey = GlobalKey<MusicToggleSheetState>();
  dynamic _toggleListId;
  MusicInfo? _toggleMusic;
  double _layoutHeight = 0;
  bool _isShowMultipleModeBar = false;
  bool _isShowSearchBarModeBar = false;
  MusicSelectInfo? _selectedInfo;
  final _edge = ScrollEdgeController();

  @override
  void dispose() {
    if (_isShowMultipleModeBar) homeBottomToolbar.value = null;
    _edge.dispose();
    _selectedCount.dispose();
    super.dispose();
  }

  /// 处理返回键或返回手势：多选中先退出多选。返回 true 表示已处理。
  bool handleBack() {
    if (!_isShowMultipleModeBar) return false;
    _handleExitSelect();
    return true;
  }

  /// 离开歌曲列表（回到收藏网格）时调用，退出多选。
  void reset() {
    if (_isShowMultipleModeBar) _handleExitSelect();
  }

  List<MusicInfo> get _selected => _listKey.currentState?.getSelectedList() ?? const [];

  MusicSelectInfo _multiInfo() {
    final list = _selected;
    return MusicSelectInfo(musicInfo: list.first, index: -1, listId: listState.activeListId, selectedList: list);
  }

  // 多选时替换标签栏的底部工具栏：稍后播放、添加到、移动到、移除，以及「⋯」（区间选择、调整位置、上传）。
  // 没有选中歌曲时除「⋯」外都不可用。
  Widget _selectionToolbar() => ValueListenableBuilder<int>(
        valueListenable: _selectedCount,
        builder: (context, n, _) {
          VoidCallback? when(VoidCallback f) => n == 0 ? null : f;
          return HomeToolbar(actions: [
            HomeToolbarAction(CupertinoIcons.clock, context.t('play_later'), when(() {
              final info = _multiInfo();
              handlePlayLater(info.listId, info.musicInfo, info.selectedList, _handleExitSelect);
            })),
            HomeToolbarAction(CupertinoIcons.folder_badge_plus, context.t('add_to'), when(() => _handleAddMusic(_multiInfo(), false))),
            HomeToolbarAction(CupertinoIcons.folder, context.t('move_to'), when(() => _handleAddMusic(_multiInfo(), true))),
            HomeToolbarAction(CupertinoIcons.minus_circle, context.t('delete'), when(() {
              final info = _multiInfo();
              handleRemove(info.listId, info.musicInfo, info.selectedList, _handleExitSelect);
            }), destructive: true),
            HomeToolbarAction(CupertinoIcons.ellipsis, context.t('list_more'), _showSelectionMore, anchorKey: _moreKey),
          ]);
        },
      );

  Future<void> _showSelectionMore() async {
    final ctx = _moreKey.currentContext;
    final n = _selectedCount.value;
    final id = await showIosPullDownMenu<String>(
      context: ctx ?? context,
      anchor: ctx == null ? null : iosMenuAnchorOf(ctx),
      sections: [
        IosMenuSection([
          IosMenuItem('range', context.t('list_select_range_mode'), icon: CupertinoIcons.arrow_up_arrow_down, checked: _selectMode == 'range'),
        ]),
        if (n > 0)
          IosMenuSection([
            IosMenuItem('position', context.t('change_position'), icon: CupertinoIcons.arrow_up_to_line),
            IosMenuItem('upload', context.t('cloud_upload_selected'), icon: CupertinoIcons.cloud_upload),
          ]),
      ],
    );
    if (!mounted || id == null) return;
    switch (id) {
      case 'range':
        _handleSwitchSelectMode(_selectMode == 'range' ? 'single' : 'range');
      case 'position':
        if (_selected.isNotEmpty) _musicPositionKey.currentState?.show(_multiInfo());
      case 'upload':
        final songs = [..._selected];
        if (songs.isEmpty) return;
        _handleExitSelect();
        handleUploadSongs(context, songs);
    }
  }

  void _handleMultiSelect() {
    if (_isShowMultipleModeBar) return;
    if (_isShowSearchBarModeBar) {
      _multipleModeBarKey.currentState?.setVisibleBar(false);
    } else {
      _activeListKey.currentState?.setVisibleBar(false);
    }
    _isShowMultipleModeBar = true;
    _multipleModeBarKey.currentState?.show();
    _listKey.currentState?.setIsMultiSelectMode(true);
    homeBottomToolbar.value = _selectionToolbar();
  }

  void _handleExitSelect() {
    if (!_isShowMultipleModeBar) return;
    if (_isShowSearchBarModeBar) {
      _multipleModeBarKey.currentState?.setVisibleBar(true);
    } else {
      _activeListKey.currentState?.setVisibleBar(true);
    }
    _multipleModeBarKey.currentState?.exitSelectMode();
    _listKey.currentState?.setIsMultiSelectMode(false);
    _isShowMultipleModeBar = false;
    _handleSwitchSelectMode('single');
    homeBottomToolbar.value = null;
  }

  void _handleSwitchSelectMode(SelectMode mode) {
    _selectMode = mode;
    _listKey.currentState?.setSelectMode(mode);
  }

  void _showMenu(MusicInfo musicInfo, int index, Rect? anchor, Widget? preview) {
    _listMenuKey.currentState?.show(
      MusicSelectInfo(musicInfo: musicInfo, index: index, listId: listState.activeListId, selectedList: const []),
      anchor: anchor,
      preview: preview,
    );
  }

  // 桌面端右键多行高亮选中时的菜单，在 PC 上取代多选工具栏，只列能批量执行的操作：
  // 稍后播放、添加到、移动到、调整位置、下载（全是本地歌曲时不显示）、上传到网盘、移除。
  Future<void> _showSelectionMenu(List<MusicInfo> selection, Rect anchor) async {
    if (selection.isEmpty) return;
    final id = await showIosPullDownMenu<String>(
      context: context,
      anchor: anchor,
      sections: [
        IosMenuSection([
          IosMenuItem('playLater', context.t('play_later'), icon: CupertinoIcons.clock),
          IosMenuItem('add', context.t('add_to'), icon: CupertinoIcons.folder_badge_plus),
          IosMenuItem('move', context.t('move_to'), icon: CupertinoIcons.folder),
          IosMenuItem('position', context.t('change_position'), icon: CupertinoIcons.arrow_up_to_line),
        ]),
        IosMenuSection([
          if (selection.any((s) => s.source != 'local')) IosMenuItem('download', context.t('cloud_download_song'), icon: CupertinoIcons.arrow_down_circle),
          IosMenuItem('upload', context.t('cloud_upload_selected'), icon: CupertinoIcons.cloud_upload),
        ]),
        IosMenuSection([
          IosMenuItem('remove', context.t('delete'), icon: CupertinoIcons.minus_circle, destructive: true),
        ]),
      ],
    );
    if (!mounted || id == null) return;
    final info = MusicSelectInfo(musicInfo: selection.first, index: -1, listId: listState.activeListId, selectedList: selection);
    switch (id) {
      case 'playLater':
        handlePlayLater(info.listId, info.musicInfo, info.selectedList, _handleExitSelect);
      case 'add':
        _handleAddMusic(info, false);
      case 'move':
        _handleAddMusic(info, true);
      case 'position':
        _musicPositionKey.currentState?.show(info);
      case 'download':
        handleSongsDownload(selection);
      case 'upload':
        handleUploadSongs(context, selection);
      case 'remove':
        handleRemove(info.listId, info.musicInfo, info.selectedList, _handleExitSelect);
    }
  }

  void _handleShowSearch() {
    _isShowSearchBarModeBar = true;
    if (_isShowMultipleModeBar) {
      _multipleModeBarKey.currentState?.setVisibleBar(false);
    } else {
      _activeListKey.currentState?.setVisibleBar(false);
    }
    _listSearchBarKey.currentState?.show();
  }

  void _handleExitSearch() {
    _isShowSearchBarModeBar = false;
    _listMusicSearchKey.currentState?.hide();
    _listSearchBarKey.currentState?.hide();
    if (_isShowMultipleModeBar) {
      _multipleModeBarKey.currentState?.setVisibleBar(true);
    } else {
      _activeListKey.currentState?.setVisibleBar(true);
    }
  }

  void _handleScrollToInfo(MusicInfo info) {
    _listKey.currentState?.scrollToInfo(info);
    _handleExitSearch();
  }

  void _handleAddMusic(MusicSelectInfo info, bool isMove) {
    if (info.selectedList.isNotEmpty) {
      _musicMultiAddKey.currentState?.show(MusicMultiAddSelectInfo(selectedList: info.selectedList, listId: info.listId, isMove: isMove));
    } else {
      _musicAddKey.currentState?.show(MusicAddSelectInfo(musicInfo: info.musicInfo, listId: info.listId, isMove: isMove));
    }
  }

  void _handleEditMetadata(MusicSelectInfo info) {
    if (info.musicInfo.source != 'local') return;
    _selectedInfo = info;
    _metadataEditKey.currentState?.show(info.musicInfo.meta['filePath'].toString());
  }

  void _handleUpdateMetadata(Metadata info) {
    final s = _selectedInfo;
    if (s == null || s.musicInfo.source != 'local') return;
    handleUpdateMusicInfo(s.listId, s.musicInfo, {'name': info.name, 'singer': info.singer, 'albumName': info.albumName});
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ScrollEdgeHeader(controller: _edge, child: SizedBox(
        height: _activeListHeight(),
        child: Stack(children: [
          Positioned.fill(child: ActiveList(
            key: _activeListKey,
            onShowSearchBar: _handleShowSearch,
            onScrollToTop: () => _listKey.currentState?.scrollToTop(),
            // PC 用 ⌘/Ctrl、Shift 单击高亮多选，右键批量操作，不提供勾选式的「选择」模式。
            onShowMenu: (anchor) => widget.onShowListMenu(anchor, isDesktopPlatform ? null : () => _listKey.currentState?.enterSelectMode()),
            onBack: widget.onBack,
          )),
          // 桌面端的多选栏和列表内搜索栏只盖住头部底部的按钮行。
          if (isDesktopPlatform)
            Positioned(
              left: desktopActiveListToolbarInsets.left,
              right: desktopActiveListToolbarInsets.right,
              bottom: desktopActiveListToolbarInsets.bottom,
              height: desktopActiveListToolbarHeight,
              child: Stack(children: _headerBars()),
            )
          else
            ..._headerBars(),
        ]),
      )),
      Expanded(
        child: LayoutBuilder(builder: (context, constraints) {
          _layoutHeight = constraints.maxHeight;
          return Stack(children: [
            Positioned.fill(
              child: ScrollEdgeBody(
                controller: _edge,
                child: MusicListView(
                  key: _listKey,
                  selectedCount: _selectedCount,
                  onShowMenu: _showMenu,
                  onShowSelectionMenu: _showSelectionMenu,
                  onMuiltSelectMode: _handleMultiSelect,
                  onSelectAll: (isAll) => _multipleModeBarKey.currentState?.setIsSelectAll(isAll),
                ),
              ),
            ),
            ListMusicSearch(key: _listMusicSearchKey, onScrollToInfo: _handleScrollToInfo),
            MusicAddModal(key: _musicAddKey, onAdded: _handleExitSelect),
            MusicMultiAddModal(key: _musicMultiAddKey, onAdded: _handleExitSelect),
            MusicPositionModal(
              key: _musicPositionKey,
              onUpdatePosition: (info, position) => handleUpdateMusicPosition(position, info.listId, info.musicInfo, info.selectedList, _handleExitSelect),
            ),
            MusicListMenu(
              key: _listMenuKey,
              onPlayLater: (info) => handlePlayLater(info.listId, info.musicInfo, info.selectedList, _handleExitSelect),
              onRemove: (info) => handleRemove(info.listId, info.musicInfo, info.selectedList, _handleExitSelect),
              onSelect: isDesktopPlatform ? null : (info) => _listKey.currentState?.enterSelectMode(info.musicInfo),
              onDislikeMusic: (info) => handleDislikeMusic(info.musicInfo),
              onCopyName: (info) => handleShare(info.musicInfo),
              onMusicSourceDetail: (info) => handleShowMusicComment(info.musicInfo),
              onAdd: (info) => _handleAddMusic(info, false),
              onMove: (info) => _handleAddMusic(info, true),
              onEditMetadata: _handleEditMetadata,
              onChangePosition: (info) => _musicPositionKey.currentState?.show(info),
              onToggleSource: (info) {
                _toggleListId = info.listId;
                _toggleMusic = info.musicInfo;
                _musicToggleKey.currentState?.show(info.musicInfo);
              },
              onRemoveCache: (info) => clearMusicUrl(info.musicInfo),
            ),
            MetadataEditModal(key: _metadataEditKey, onUpdate: _handleUpdateMetadata),
            MusicToggleSheet(
              key: _musicToggleKey,
              actions: [
                MusicToggleAction(
                  label: context.t('music_toggle__replace'),
                  primary: true,
                  onPress: (picked) {
                    final current = _toggleMusic;
                    if (current == null) return Future.value(true);
                    return handleToggleSource(_toggleListId, current, picked);
                  },
                ),
              ],
            ),
          ]);
        }),
      ),
    ]);
  }

  double _activeListHeight() => isDesktopPlatform ? desktopActiveListHeight : IosTabHeader.height;

  List<Widget> _headerBars() => [
        MultipleModeBar(
          key: _multipleModeBarKey,
          selectedCount: _selectedCount,
          onSelectAll: (isAll) => _listKey.currentState?.selectAll(isAll),
          onExitSelectMode: _handleExitSelect,
        ),
        ListSearchBar(
          key: _listSearchBarKey,
          onSearch: (keyword) => _listMusicSearchKey.currentState?.search(keyword, _layoutHeight),
          onExitSearch: _handleExitSearch,
        ),
      ];
}
