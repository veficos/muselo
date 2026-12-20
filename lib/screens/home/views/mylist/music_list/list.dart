import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_states.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../components/common/virtualized_list.dart';

import '../../../../../components/common/view_clipping.dart';
import '../../../../../config/constant.dart' show ListIds;
import '../../../../../config/global_data.dart';
import '../../../../../config/legacy_values.dart' show legacyTruthy;
import '../../../../../utils/legacy_string.dart'
    show legacyJsonNumber, legacyJsonEqual;
import '../../../../../utils/legacy_undefined.dart' show legacyProperty;
import '../../../../../core/list.dart';
import '../../../../../core/player/player.dart';
import '../../../../../event/app_event.dart';
import '../../../../../event/state_event.dart';
import '../../../../../models/types.dart';
import '../../../../../store/list/state.dart';
import '../../../../../store/player/state.dart';
import '../../../../../store/setting/hook.dart';
import '../../../../../utils/data.dart'
    show getListPosition, getListPrevSelectId, saveListPosition;
import '../../../../../utils/tools.dart';
import 'list_item.dart';
import '../index.dart' show myListOpenedId;
import '../../../../../desktop/song_table.dart';
import '../../../../../store/common/hook.dart' show AssertApiSupportBuilder;
import '../../../../../utils/platform_features.dart' show isDesktopPlatform;
import 'list_action.dart' as music_action;
import '../../../../../components/ios/ios_swipe_actions.dart';
import '../../../../../store/setting/state.dart';
import 'multiple_mode_bar.dart' show SelectMode;
import '../../../../../utils/frame.dart';
import '../../../../../components/glass/chrome_inset.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../components/common/scroll_to_top_button.dart';

class MusicListView extends StatefulWidget {
  /// 歌曲菜单：[anchor] 为触发控件的屏幕矩形；长按时带 [preview]（上下文菜单）。
  final void Function(MusicInfo musicInfo, int index, Rect? anchor, Widget? preview)
  onShowMenu;

  /// 桌面：右键的行属于多行高亮选中时的菜单，作用于整组选中（按显示顺序）。
  final void Function(List<MusicInfo> selection, Rect anchor)? onShowSelectionMenu;
  final VoidCallback onMuiltSelectMode;
  final void Function(bool isAll) onSelectAll;

  /// 已选歌曲数（由父级持有，供多选顶栏标题与底部工具栏使用）。
  final ValueNotifier<int> selectedCount;
  const MusicListView({
    super.key,
    required this.selectedCount,
    required this.onShowMenu,
    this.onShowSelectionMenu,
    required this.onMuiltSelectMode,
    required this.onSelectAll,
  });
  @override
  State<MusicListView> createState() => MusicListViewState();
}

class MusicListViewState extends State<MusicListView>
    with SettingWatcher<MusicListView> {
  final _controller = NativeClippingScrollController();

  /// 多选模式下隐藏「回到顶部」按钮（底部有多选操作条）。
  final _multiSelectNotifier = ValueNotifier(false);
  List<MusicInfo> _list = [];
  bool _listFirstScroll = false;
  bool _isMultiSelectMode = false;
  SelectMode _selectMode = 'single';
  int _prevSelectIndex = -1;
  List<MusicInfo> _selectedList = [];
  dynamic _currentListId = '';
  bool _waitJumpListPosition = false;
  bool _isUpdatingList = true;
  bool _loaded = false;
  final RowInfo _rowInfo = getRowInfo();
  dynamic _activeIndex = -1;

  @override
  List<String> get watchSettingKeys => const [
    'list.isShowAlbumName',
    'list.isShowInterval',
  ];

  int get _rowNum => _rowInfo.rowNum ?? 1;

  /// 列表里是否混有多个来源：只有这时才在每行显示来源徽标。
  bool _mixedSources = false;

  void setIsMultiSelectMode(bool v) {
    setState(() => _isMultiSelectMode = v);
    _multiSelectNotifier.value = v;
    if (!v) {
      _prevSelectIndex = -1;
      _handleUpdateSelectedList([]);
    }
  }

  /// 从「⋯ › 选择」进入多选（一首都没选）。
  void enterSelectMode() {
    if (_isMultiSelectMode) return;
    widget.onMuiltSelectMode();
  }

  void setSelectMode(SelectMode mode) => _selectMode = mode;

  void selectAll(bool isAll) {
    setState(() => _selectedList = isAll ? [..._list] : []);
    widget.selectedCount.value = _selectedList.length;
  }

  void _updateMixedSources() {
    final first = _list.isEmpty ? null : _list.first.source;
    _mixedSources = _list.any((m) => m.source != first);
  }

  List<MusicInfo> getSelectedList() => _selectedList;

  void _scrollToIndex(dynamic index, {bool animated = true}) {
    if (!_controller.hasClients) return;
    final rawRow = legacyJsonNumber(index) / _rowNum;
    final rowCount = (_list.length / _rowNum).ceil();
    if (!rawRow.isFinite || rawRow < 0 || rawRow.floor() >= rowCount) {
      throw RangeError('scrollToIndex out of range: $index');
    }
    final row = rawRow.floor();
    final viewport = _controller.position.viewportDimension;
    final offset = (row * musicItemHeight - (viewport - musicItemHeight) * 0.3)
        .clamp(0.0, _controller.position.maxScrollExtent);
    if (animated) {
      _controller.animateTo(
        offset,
        duration: MuseloMotion.standard,
        curve: MuseloMotion.standardCurve,
      );
    } else {
      _controller.jumpTo(offset);
    }
  }

  void scrollToInfo(MusicInfo info) {
    getListMusics(listState.activeListId).then((list) {
      final index = list.indexWhere((m) => m.id == info.id);
      if (index < 0) return;
      _scrollToIndex(index);
    });
  }

  void scrollToTop() {
    if (_controller.hasClients) {
      _controller.animateTo(
        0,
        duration: MuseloMotion.standard,
        curve: MuseloMotion.standardCurve,
      );
    }
  }

  /// 首次挂载时恢复上次的列表；桌面侧边栏已经要求打开某个列表时以当前列表为准
  /// （异步读到的旧 id 晚到会把刚打开的列表换掉）。
  void _restoreList(dynamic prevId) => _updateList(myListOpenedId.value != null ? listState.activeListId : prevId);

  void _updateList(dynamic id) {
    if (legacyJsonEqual(_currentListId, id)) return;
    _isUpdatingList = true;
    setState(() {
      _list = [];
      _loaded = false;
    });
    _currentListId = id;
    Future.wait([getListMusics(id), getListPosition(id)]).then((r) {
      final list = r[0] as List<MusicInfo>;
      final position = r[1] as double;
      requestAnimationFrame(() {
        if (!mounted || !legacyJsonEqual(_currentListId, id)) return;
        setState(() {
          _selectedList = [];
          _list = [...list];
          _loaded = true;
          _updateMixedSources();
        });
        widget.selectedCount.value = 0;
        _updateActiveIndex();
        requestAnimationFrame(() {
          _isUpdatingList = false;
          _listFirstScroll = true;
          if (_waitJumpListPosition) {
            _waitJumpListPosition = false;
            final idx = legacyProperty(playerState.playInfo, 'playIndex');
            if (legacyJsonEqual(playerState.playMusicInfoListId, id) &&
                legacyJsonNumber(idx) > -1) {
              try {
                _scrollToIndex(idx, animated: false);
                return;
              } catch (_) {
              }
            }
          }
          if (_controller.hasClients) {
            _controller.jumpTo(
              position.clamp(0.0, _controller.position.maxScrollExtent),
            );
          }
        });
      });
    });
  }

  void _handleChange(List<dynamic> ids) {
    if (!ids.contains(listState.activeListId)) return;
    final id = listState.activeListId;
    getListMusics(id).then((list) {
      if (!mounted || !legacyJsonEqual(_currentListId, id)) return;
      setState(() {
        _selectedList = [];
        _list = [...list];
        _updateMixedSources();
      });
      widget.selectedCount.value = 0;
    });
  }

  void _handleJumpPosition() {
    requestAnimationFrame(() {
      final listId = playerState.playMusicInfoListId;
      if (listId == null) return;
      final idx = legacyProperty(playerState.playInfo, 'playIndex');
      if (!legacyJsonEqual(listId, listState.activeListId)) {
        setActiveList(listId);
        if (!legacyJsonEqual(_currentListId, listId)) _waitJumpListPosition = true;
      } else if (legacyJsonNumber(idx) > -1) {
        if (_isUpdatingList) {
          _waitJumpListPosition = true;
        } else {
          try {
            _scrollToIndex(idx);
          } catch (_) {
          }
        }
      }
    });
  }

  void _updateActiveIndex([dynamic _]) {
    final idx = legacyJsonEqual(playerState.playMusicInfoListId, listState.activeListId)
        ? legacyProperty(playerState.playInfo, 'playIndex')
        : -1;
    if (idx != _activeIndex && mounted) setState(() => _activeIndex = idx);
  }

  @override
  void initState() {
    super.initState();
    if (muselo.jumpMyListPosition) {
      muselo.jumpMyListPosition = false;
      final listId = playerState.playMusicInfoListId;
      if (listId != null) {
        _waitJumpListPosition = true;
        _updateList(listId);
      } else {
        getListPrevSelectId().then(_restoreList);
      }
    } else {
      getListPrevSelectId().then(_restoreList);
    }
    _controller.addListener(_handleScroll);
    stateEvent.on('mylistToggled', _updateList);
    stateEvent.on('mylistToggled', _updateActiveIndex);
    stateEvent.on('playInfoChanged', _updateActiveIndex);
    stateEvent.on('playMusicInfoChanged', _updateActiveIndex);
    appEvent.on('myListMusicUpdate', _handleChange);
    appEvent.on('jumpListPosition', _handleJumpPosition);
  }

  @override
  void dispose() {
    stateEvent.off('mylistToggled', _updateList);
    stateEvent.off('mylistToggled', _updateActiveIndex);
    stateEvent.off('playInfoChanged', _updateActiveIndex);
    stateEvent.off('playMusicInfoChanged', _updateActiveIndex);
    appEvent.off('myListMusicUpdate', _handleChange);
    appEvent.off('jumpListPosition', _handleJumpPosition);
    _controller.dispose();
    _multiSelectNotifier.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (_listFirstScroll) {
      _listFirstScroll = false;
      return;
    }
    saveListPosition(listState.activeListId, _controller.offset);
  }

  void _handleUpdateSelectedList(
    List<MusicInfo> newList, {
    List<MusicInfo>? renderList,
    void Function(bool)? onSelectAll,
  }) {
    final list = renderList ?? _list;
    final notify = onSelectAll ?? widget.onSelectAll;
    if (_selectedList.isNotEmpty && newList.length == list.length) {
      notify(true);
    } else if (_selectedList.length == list.length) {
      notify(false);
    }
    setState(() => _selectedList = newList);
    widget.selectedCount.value = newList.length;
  }

  List<MusicInfo> _slice(List<MusicInfo> list, int start, int end) {
    final from = (start < 0 ? list.length + start : start).clamp(
      0,
      list.length,
    );
    final to = (end < 0 ? list.length + end : end).clamp(0, list.length);
    return to <= from ? [] : list.sublist(from, to);
  }

  void _handleSelect(
    MusicInfo item,
    int pressIndex,
    List<MusicInfo> renderList,
    void Function(bool) onSelectAll,
  ) {
    List<MusicInfo> newList;
    if (_selectMode == 'single') {
      _prevSelectIndex = pressIndex;
      newList = [..._selectedList];
      if (!newList.remove(item)) newList.add(item);
    } else {
      if (_selectedList.isNotEmpty) {
        final prev = _prevSelectIndex;
        if (prev == pressIndex) {
          newList = [];
        } else if (pressIndex > prev) {
          newList = _slice(renderList, prev, pressIndex + 1);
        } else {
          newList = _slice(renderList, pressIndex, prev + 1).reversed.toList();
        }
      } else {
        newList = [item];
        _prevSelectIndex = pressIndex;
      }
    }
    _handleUpdateSelectedList(
      newList,
      renderList: renderList,
      onSelectAll: onSelectAll,
    );
  }

  void _handlePress(
    MusicInfo item,
    int index,
    List<MusicInfo> renderList,
    void Function(bool) onSelectAll,
  ) {
    requestAnimationFrame(() {
      if (!muselo.homePagerIdle) return;
      if (_isMultiSelectMode) {
        _handleSelect(item, index, renderList, onSelectAll);
      } else {
        playList(listState.activeListId, index);
      }
    });
  }

  /// 桌面表格换了排序：只影响显示顺序。
  void _setDesktopSort(DesktopTrackSort? sort) => setState(() => setDesktopTrackSort('mylist:${listState.activeListId}', sort));

  /// 桌面：⌘/Ctrl + 单击加选 / 取消，Shift + 单击连选；不在多选模式时先进入多选并选中这一首。
  void _handleModifierTap(MusicInfo item, int index, bool range, [List<MusicInfo>? renderList]) {
    if (!_isMultiSelectMode) {
      widget.onMuiltSelectMode();
      _prevSelectIndex = index;
      _handleUpdateSelectedList([item]);
      return;
    }
    final prev = _selectMode;
    _selectMode = range ? 'range' : 'single';
    _handleSelect(item, index, renderList ?? _list, widget.onSelectAll);
    _selectMode = prev;
  }

  /// 长按歌曲：弹出带预览的上下文菜单（多选模式下不响应）。进入多选改由「⋯ › 选择」。
  void _handleLongPress(MusicInfo item, int index, Rect? rowRect, bool isShowAlbumName) {
    if (_isMultiSelectMode || rowRect == null) return;
    widget.onShowMenu(item, index, rowRect, MusicListItemPreview(item: item, isShowAlbumName: isShowAlbumName));
  }

  @override
  Widget build(BuildContext context) {
    final isShowAlbumName = legacyTruthy(setting('list.isShowAlbumName'));
    final isShowInterval = legacyTruthy(setting('list.isShowInterval'));
    final selectedSet = Set<MusicInfo>.identity()..addAll(_selectedList);
    final renderList = _list;
    final onSelectAll = widget.onSelectAll;
    final onMultiSelect = widget.onMuiltSelectMode;
    final onShowMenu = widget.onShowMenu;
    if (_loaded && _list.isEmpty) return const _EmptyList();
    return Stack(children: [
      Positioned.fill(child: _buildList(context, renderList, onSelectAll, onMultiSelect, onShowMenu, isShowAlbumName, isShowInterval, selectedSet)),
      ValueListenableBuilder<bool>(
        valueListenable: _multiSelectNotifier,
        builder: (context, multi, _) => ScrollToTopButton(controller: _controller, hidden: multi),
      ),
    ]);
  }

  Widget _buildList(
    BuildContext context,
    List<MusicInfo> renderList,
    void Function(bool) onSelectAll,
    VoidCallback onMultiSelect,
    dynamic onShowMenu,
    bool isShowAlbumName,
    bool isShowInterval,
    Set<MusicInfo> selectedSet,
  ) {
    if (isDesktopPlatform) return _buildDesktopTable(renderList, onSelectAll, onShowMenu, isShowInterval, selectedSet);
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = constraints.maxWidth * _rowInfo.rowWidth;
        // 打开了「左右滑动切换标签页」时横向手势归分页使用，行的左滑删除关掉（默认关闭该选项，左滑删除可用）
        final swipeEnabled = !_isMultiSelectMode && settingState.setting['common.homePageScroll'] != true;
        return ViewClippingViewport(
          scrollController: _controller,
          child: VirtualizedListView(
            padding: EdgeInsets.only(bottom: ChromeInset.bottomOf(context)),
            controller: _controller,
            rowKeys: virtualListRowKeys(_list, _rowNum),
            extent: musicItemHeight,
            itemBuilder: (context, row) => Row(
              children: [
                for (
                  var i = row * _rowNum;
                  i < row * _rowNum + _rowNum && i < _list.length;
                  i++
                )
                  ViewClippingCell(
                    key: ValueKey(_list[i]['id']),
                    // 行尾左滑「移除」。首页开启左右滑动切换页面时不启用，避免与分页抢手势；
                    // 多选模式下也不启用。
                    child: IosSwipeActions(
                      enabled: swipeEnabled,
                      action: IosSwipeAction(
                        label: i18n.t('list_remove'),
                        onPress: () => music_action.handleRemove(_currentListId, _list[i], const [], () {}),
                      ),
                      child: MusicListItem(
                      item: _list[i],
                      index: i,
                      active: legacyJsonEqual(_activeIndex, i),
                      isSelected: selectedSet.contains(_list[i]),
                      width: itemWidth,
                      isShowAlbumName: isShowAlbumName,
                      isShowInterval: isShowInterval,
                      onPress: (item, index) =>
                          _handlePress(item, index, renderList, onSelectAll),
                      selectMode: _isMultiSelectMode,
                      showSource: _mixedSources,
                      onLongPress: (item, index, rect) => _handleLongPress(item, index, rect, isShowAlbumName),
                      onShowMenu: (item, index, anchor) => onShowMenu(item, index, anchor, null),
                    ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

extension _DesktopTable on MusicListViewState {
  String get _sortKey => 'mylist:${listState.activeListId}';

  /// 桌面：固定表头 + 多列歌曲表格（lists-and-tables.md › macOS）。表头不随列表滚动。
  /// 点表头按标题 / 歌手 / 专辑 / 时长 / 文件名排序（只改变显示顺序，不改列表本身；永久排序仍用「排序歌曲…」）。
  /// 排序时：双击按显示顺序播放（作为临时列表），连选按显示顺序；菜单仍拿列表里的原始序号。
  Widget _buildDesktopTable(
    List<MusicInfo> renderList,
    void Function(bool) onSelectAll,
    dynamic onShowMenu,
    bool isShowInterval,
    Set<MusicInfo> selectedSet,
  ) {
    final sort = desktopTrackSortOf(_sortKey);
    final order = sort == null ? null : desktopTrackOrder(_list, sort);
    final view = order == null ? _list : [for (final i in order) _list[i]];
    return LayoutBuilder(builder: (context, constraints) => DesktopTrackColumnsBuilder(builder: (context) {
      final columns = DesktopTrackColumns.of(constraints.maxWidth - desktopTableInset * 2, time: isShowInterval, table: 'mylist');
      return Column(children: [
        DesktopTrackHeader(
          columns: columns,
          sort: sort,
          onSort: _setDesktopSort,
        ),
        Expanded(
          child: ViewClippingViewport(
            scrollController: _controller,
            child: VirtualizedListView(
              padding: EdgeInsets.only(top: 4, bottom: ChromeInset.bottomOf(context)),
              controller: _controller,
              rowKeys: virtualListRowKeys(view, 1),
              extent: musicItemHeight,
              itemBuilder: (context, i) {
                final item = view[i];
                final original = order == null ? i : order[i];
                return ViewClippingCell(
                  key: ValueKey(item['id']),
                  child: AssertApiSupportBuilder(
                    source: item.source,
                    builder: (context, isSupported) => DesktopTrackRow(
                      item: item,
                      index: i,
                      columns: columns,
                      active: order == null ? legacyJsonEqual(_activeIndex, i) : null,
                      showSource: _mixedSources,
                      dimmed: !isSupported,
                      selectMode: _isMultiSelectMode,
                      isSelected: selectedSet.contains(item),
                      onActivate: () => order == null
                          ? _handlePress(item, i, renderList, onSelectAll)
                          : _playSorted(item, i, view, onSelectAll),
                      onContextMenu: (anchor) => onShowMenu(item, original, anchor, null),
                      onMore: (anchor) => onShowMenu(item, original, anchor, null),
                      onModifierTap: (range) => _handleModifierTap(item, i, range, view),
                      rows: view,
                      onSelectionContextMenu: widget.onShowSelectionMenu,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ]);
    }));
  }

  void _playSorted(MusicInfo item, int index, List<MusicInfo> view, void Function(bool) onSelectAll) {
    if (_isMultiSelectMode) {
      _handleSelect(item, index, view, onSelectAll);
      return;
    }
    final id = listState.activeListId;
    setTempList('sorted__$id', view).then((_) => playList(ListIds.temp, index));
  }
}

/// 空列表：iOS 的空状态版式——图标、标题、一行说明，垂直居中略偏上。
class _EmptyList extends StatelessWidget {
  const _EmptyList();

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: ChromeInset.bottomOf(context)),
        child: IosEmptyState(
          icon: CupertinoIcons.music_note_list,
          title: context.t('list_empty_title'),
          message: context.t('list_empty_tip'),
        ),
      );
}
