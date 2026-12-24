import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import '../../screens/cloud_drive/actions.dart' show handleSongsDownload, handleUploadSongs;
import '../../utils/hooks/use_back_handler.dart' show addBackHandler;
import '../../utils/platform_features.dart' show isDesktopPlatform;

import '../../config/constant.dart';
import '../../core/list.dart';
import '../../screens/home/components/bottom_chrome.dart' show HomeToolbar, HomeToolbarAction;
import '../../store/common/hook.dart' show StatusbarHeightBuilder;
import '../../store/setting/state.dart';
import '../../utils/log.dart';
import '../../utils/tools.dart';
import '../ios/ios_pull_down_menu.dart';
import '../music_add_modal/index.dart';
import '../music_multi_add_modal/index.dart';
import '../music_toggle_sheet.dart';
import '../../lang/i18n.dart';
import 'list.dart';
import 'list_action.dart';
import 'list_menu.dart';
import 'multiple_mode_bar.dart';

export 'list.dart' show ListStatus;

class OnlineList extends StatefulWidget {
  final Future<void> Function()? onRefresh;
  final VoidCallback onLoadMore;
  final void Function(int index)? onPlayList;

  /// 播放了列表中的某一首（单击播放、换源后播放、稍后播放）。
  final void Function(Map<String, dynamic> musicInfo)? onPlayed;
  final double? progressViewOffset;

  /// 列表头（对应 ListHeaderComponent）
  final Widget? listHeader;
  final bool checkHomePagerIdle;

  /// 'full' | 'medium'
  final String? rowType;

  /// 排行榜：行首显示名次。
  final bool showRank;

  /// false 时不显示时长（排行榜）。
  final bool showInterval;

  /// 多选时底部工具栏的去处：首页里是 homeBottomToolbar（取代标签栏），歌单详情页是它自己的底部栏位。
  final ValueNotifier<Widget?> toolbarHost;

  /// 列表铺到状态栏下面（歌单详情）：多选顶栏要让出状态栏。
  final bool underStatusBar;
  const OnlineList({
    super.key,
    this.onRefresh,
    required this.onLoadMore,
    this.onPlayList,
    this.onPlayed,
    this.progressViewOffset,
    this.listHeader,
    this.checkHomePagerIdle = false,
    this.rowType,
    this.showRank = false,
    this.showInterval = true,
    required this.toolbarHost,
    this.underStatusBar = false,
  });
  @override
  State<OnlineList> createState() => OnlineListState();
}

class OnlineListState extends State<OnlineList> {
  final _listKey = GlobalKey<OnlineListViewState>();
  final _barKey = GlobalKey<MultipleModeBarState>();
  final _addKey = GlobalKey<MusicAddModalState>();
  final _multiAddKey = GlobalKey<MusicMultiAddModalState>();
  final _menuKey = GlobalKey<OnlineListMenuState>();
  final _toggleKey = GlobalKey<MusicToggleSheetState>();
  final _moreKey = GlobalKey();
  final _selectedCount = ValueNotifier(0);
  SelectMode _selectMode = 'single';
  bool _selecting = false;
  Widget? _toolbar;

  void setList(List<Map<String, dynamic>> list, {bool isAppend = false, bool showSource = false}) {
    _listKey.currentState?.setList(list, isAppend, showSource);
    _barKey.currentState?.setIsSelectAll(false);
  }

  void setStatus(ListStatus val) => _listKey.currentState?.setStatus(val);

  /// 进入多选（一首都没选），例如排行榜顶栏「⋯ › 选择歌曲」。
  void enterSelectMode() => _listKey.currentState?.enterSelectMode();

  @override
  void dispose() {
    _removeDesktopBack?.call();
    _releaseToolbar();
    _selectedCount.dispose();
    super.dispose();
  }

  void _releaseToolbar() {
    if (_toolbar != null && identical(widget.toolbarHost.value, _toolbar)) widget.toolbarHost.value = null;
    _toolbar = null;
  }

  /// 桌面：首页里的列表不在推入的页面上，窗口的返回（Esc / 返回键）走全局返回处理，
  /// 多选时在这里登记一个，先退出多选而不是切回上一个页面。
  void Function()? _removeDesktopBack;

  void _handleMultiSelect() {
    if (_selecting) return;
    if (isDesktopPlatform) {
      _removeDesktopBack?.call();
      _removeDesktopBack = addBackHandler(() {
        if (!_selecting) return false;
        _handleExitSelect();
        return true;
      });
    }
    setState(() => _selecting = true);
    _barKey.currentState?.show();
    _listKey.currentState?.setIsMultiSelectMode(true);
    widget.toolbarHost.value = _toolbar = _selectionToolbar();
  }

  void _handleSwitchSelectMode(SelectMode mode) {
    _selectMode = mode;
    _listKey.currentState?.setSelectMode(mode);
  }

  void _handleExitSelect() {
    _removeDesktopBack?.call();
    _removeDesktopBack = null;
    if (!_selecting) return;
    if (mounted) setState(() => _selecting = false);
    _barKey.currentState?.exitSelectMode();
    _listKey.currentState?.setIsMultiSelectMode(false);
    _handleSwitchSelectMode('single');
    _releaseToolbar();
  }

  List<Map<String, dynamic>> get _selected => [...?_listKey.currentState?.getSelectedList()];

  /// 多选时取代标签栏的底部工具栏：稍后播放、添加到、加入播放列表，以及「⋯」（区间选择）。
  Widget _selectionToolbar() => ValueListenableBuilder<int>(
        valueListenable: _selectedCount,
        builder: (context, n, _) {
          VoidCallback? when(VoidCallback f) => n == 0 ? null : f;
          return HomeToolbar(actions: [
            HomeToolbarAction(CupertinoIcons.clock, context.t('play_later'), when(() {
              final list = _selected;
              if (list.isNotEmpty) handlePlayLater(list.first, list, _handleExitSelect);
            })),
            HomeToolbarAction(CupertinoIcons.folder_badge_plus, context.t('add_to'), when(() {
              _handleAddMusic(OnlineListSelectInfo(musicInfo: const {}, selectedList: _selected));
            })),
            HomeToolbarAction(CupertinoIcons.music_note_list, context.t('list_select_add_play_list'), when(_handleAddSelectedToPlayList)),
            HomeToolbarAction(CupertinoIcons.ellipsis, context.t('list_more'), _showSelectionMore, anchorKey: _moreKey),
          ]);
        },
      );

  Future<void> _showSelectionMore() async {
    final ctx = _moreKey.currentContext;
    final id = await showIosPullDownMenu<String>(
      context: ctx ?? context,
      anchor: ctx == null ? null : iosMenuAnchorOf(ctx),
      sections: [
        IosMenuSection([
          IosMenuItem('range', context.t('list_select_range_mode'), icon: CupertinoIcons.arrow_up_arrow_down, checked: _selectMode == 'range'),
        ]),
        if (_selectedCount.value > 0)
          IosMenuSection([
            IosMenuItem('upload', context.t('cloud_upload_selected'), icon: CupertinoIcons.cloud_upload),
          ]),
      ],
    );
    if (!mounted || id == null) return;
    switch (id) {
      case 'range':
        _handleSwitchSelectMode(_selectMode == 'range' ? 'single' : 'range');
      case 'upload':
        // 在线歌曲先下载到本机再上传；选一次网盘与文件夹，逐首上传
        final songs = _selected;
        if (songs.isEmpty) return;
        _handleExitSelect();
        handleUploadSongs(context, songs);
    }
  }

  /// 「加入播放列表」：把已选歌曲加入默认列表（播放列表）。
  void _handleAddSelectedToPlayList() => _addToPlayList(_selected);

  /// 加入失败用警告框说明并可重试（iOS 没有 toast）；原始错误写日志。
  void _addToPlayList(List<Map<String, dynamic>> list) {
    if (list.isEmpty) return;
    addListMusics(ListIds.defaultList, list, settingState.setting['list.addMusicLocationType']).then<void>((_) {
      if (mounted) _handleExitSelect();
      toast(i18n.t('list_select_add_play_list_tip', {'num': list.length}));
    }).catchError((Object err) {
      log.error('add to play list failed: $err');
      showFailureAlert(i18n.t('list_edit_action_tip_add_failed'), onRetry: () => _addToPlayList(list));
    });
  }

  void _showMenu(Map<String, dynamic> musicInfo, int index, Rect? anchor, Widget? preview) {
    _menuKey.currentState?.show(
      OnlineListSelectInfo(musicInfo: musicInfo, selectedList: const []),
      anchor: anchor,
      preview: preview,
    );
  }

  /// 桌面：右键多行高亮选中时的菜单，只列能批量执行的操作（与多选工具栏相同）：
  /// 稍后播放、添加到、加入播放列表、下载、上传到网盘。
  Future<void> _showSelectionMenu(List<Map<String, dynamic>> selection, Rect anchor) async {
    if (selection.isEmpty) return;
    final id = await showIosPullDownMenu<String>(
      context: context,
      anchor: anchor,
      sections: [
        IosMenuSection([
          IosMenuItem('playLater', context.t('play_later'), icon: CupertinoIcons.clock),
          IosMenuItem('add', context.t('add_to'), icon: CupertinoIcons.folder_badge_plus),
          IosMenuItem('playList', context.t('list_select_add_play_list'), icon: CupertinoIcons.music_note_list),
        ]),
        IosMenuSection([
          IosMenuItem('download', context.t('cloud_download_song'), icon: CupertinoIcons.arrow_down_circle),
          IosMenuItem('upload', context.t('cloud_upload_selected'), icon: CupertinoIcons.cloud_upload),
        ]),
      ],
    );
    if (!mounted || id == null) return;
    switch (id) {
      case 'playLater':
        handlePlayLater(selection.first, selection, _handleExitSelect);
      case 'add':
        _handleAddMusic(OnlineListSelectInfo(musicInfo: const {}, selectedList: selection));
      case 'playList':
        _addToPlayList(selection);
      case 'download':
        handleSongsDownload(selection);
      case 'upload':
        handleUploadSongs(context, selection);
    }
  }

  void _handleAddMusic(OnlineListSelectInfo info) {
    if (info.selectedList.isNotEmpty) {
      _multiAddKey.currentState?.show(MusicMultiAddSelectInfo(selectedList: info.selectedList, listId: '', isMove: false));
    } else {
      _addKey.currentState?.show(MusicAddSelectInfo(musicInfo: info.musicInfo, listId: '', isMove: false));
    }
  }

  @override
  Widget build(BuildContext context) {
    // 返回键 / 返回手势：多选中先退出多选。用 PopScope 而不是全局返回处理：歌单详情是推入的页面，
    // 全局处理排在导航之后，返回会直接关掉页面
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleExitSelect();
      },
      child: ClipRect(
        child: Stack(children: [
          Positioned.fill(
            child: StatusbarHeightBuilder(builder: (context, statusBarHeight) {
              final topInset = widget.underStatusBar ? statusBarHeight : 0.0;
              return Stack(children: [
                Positioned.fill(
                  child: OnlineListView(
                    key: _listKey,
                    onShowMenu: _showMenu,
                    onShowSelectionMenu: _showSelectionMenu,
                    onMuiltSelectMode: _handleMultiSelect,
                    onSelectAll: (isAll) => _barKey.currentState?.setIsSelectAll(isAll),
                    onSelectionChanged: (count) => _selectedCount.value = count,
                    onRefresh: widget.onRefresh,
                    onLoadMore: widget.onLoadMore,
                    onPlayList: widget.onPlayList,
                    onPlayed: widget.onPlayed,
                    progressViewOffset: widget.progressViewOffset,
                    listHeader: widget.listHeader,
                    checkHomePagerIdle: widget.checkHomePagerIdle,
                    rowType: widget.rowType,
                    showRank: widget.showRank,
                    showInterval: widget.showInterval,
                    selectBarTopInset: topInset,
                  ),
                ),
                MultipleModeBar(
                  key: _barKey,
                  selectedCount: _selectedCount,
                  onSelectAll: (isAll) => _listKey.currentState?.selectAll(isAll),
                  onExitSelectMode: _handleExitSelect,
                  topInset: topInset,
                ),
              ]);
            }),
          ),
          MusicAddModal(key: _addKey, onAdded: _handleExitSelect),
          MusicMultiAddModal(key: _multiAddKey, onAdded: _handleExitSelect),
          OnlineListMenu(
            key: _menuKey,
            onPlayLater: (info) {
              if (info.selectedList.isEmpty) widget.onPlayed?.call(info.musicInfo);
              handlePlayLater(info.musicInfo, info.selectedList, _handleExitSelect);
            },
            onCopyName: (info) => handleShare(info.musicInfo),
            onAdd: _handleAddMusic,
            onToggleSource: (info) => _toggleKey.currentState?.show(info.musicInfo),
            onMusicSourceDetail: (info) => handleShowMusicComment(info.musicInfo),
            onRemoveCache: (info) => clearMusicUrl(info.musicInfo),
            onDislikeMusic: (info) => handleDislikeMusic(info.musicInfo),
            onSelect: (info) => _listKey.currentState?.enterSelectMode(info.musicInfo),
          ),
          // 在线歌单不属于用户，换源不改动列表：选中其他源的版本后添加到我的列表或直接播放。
          MusicToggleSheet(
            key: _toggleKey,
            actions: [
              MusicToggleAction(
                label: context.t('music_toggle__add'),
                onPress: (picked) async {
                  _addKey.currentState?.show(MusicAddSelectInfo(musicInfo: picked, listId: '', isMove: false));
                  return true;
                },
              ),
              MusicToggleAction(
                label: context.t('music_toggle__play'),
                primary: true,
                onPress: (picked) async {
                  handlePlay(picked);
                  widget.onPlayed?.call(picked);
                  return true;
                },
              ),
            ],
          ),
        ]),
      ),
    );
  }
}
