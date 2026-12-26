import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_states.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../components/common/keyed_rows.dart';

import '../../../../../config/global_data.dart';
import '../../../../../config/legacy_values.dart' show legacyTruthy;
import '../../../../../utils/legacy_string.dart'
    show legacyJsonNumber, legacyJsonEqual;
import '../../../../../utils/legacy_undefined.dart' show legacyProperty;
import '../../../../../core/list.dart';
import '../../../../../core/player/play_queue.dart';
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
import '../../../../../components/common/drag_reorder.dart';
import '../../../../../components/ios/ios_pull_down_menu.dart' show iosMenuAnchorOf;
import '../../../../../theme/theme.dart';

/// 「我的列表」中当前打开列表的歌曲视图。
///
/// 移动端为可左滑移除的多列列表，桌面为可排序的表格；两端都可拖动歌曲调整顺序（手机长按后拖动，PC 按住直接拖，
/// 多选模式与 PC 表头排序时不可拖）。负责恢复/保存滚动位置、定位播放中歌曲和多选状态；
/// 监听列表切换、播放信息变化与列表歌曲更新事件。
class MusicListView extends StatefulWidget {
  /// 打开歌曲菜单；[anchor] 为触发控件的屏幕矩形，长按时带 [preview] 以上下文菜单形式弹出。
  final void Function(MusicInfo musicInfo, int index, Rect? anchor, Widget? preview)
  onShowMenu;

  /// 桌面：右键的行属于多行选中区时触发，作用于整组选中项（按显示顺序）。
  final void Function(List<MusicInfo> selection, Rect anchor)? onShowSelectionMenu;
  final VoidCallback onMuiltSelectMode;
  final void Function(bool isAll) onSelectAll;

  /// 已选歌曲数，由父级持有，供多选顶栏标题与底部工具栏使用。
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
  final _controller = ScrollController();

  /// 多选模式时隐藏「回到顶部」按钮（底部有多选操作条）。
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

  /// 列表中是否混有多个来源；只有混合时每行才显示来源徽标。
  bool _mixedSources = false;

  /// 拖动排序：松手时先在本地挪好（避免等写入时闪回原顺序），再写入列表。
  late final _reorder = DragReorderGroup(onReorder: _handleReorder);

  /// 手机行的 GlobalKey（按歌曲 id），长按没拖动就松手时用来取整行矩形弹菜单。
  final Map<String, GlobalKey> _rowKeys = {};

  void _handleReorder(String id, int index) {
    final from = _list.indexWhere((m) => '${m['id']}' == id);
    if (from < 0) return;
    final item = _list[from];
    setState(() {
      _list = [..._list]
        ..removeAt(from)
        ..insert(index, item);
    });
    updateListMusicPosition(_currentListId, index, [item['id']]);
  }

  /// 拖动中按预览顺序排列的歌曲；未拖动时就是 [_list]。
  List<MusicInfo> _orderedList() {
    final ids = [for (final m in _list) '${m['id']}'];
    final order = _reorder.order(ids);
    if (identical(order, ids)) return _list;
    final byId = {for (final m in _list) '${m['id']}': m};
    return [for (final id in order) if (byId[id] != null) byId[id]!];
  }

  void setIsMultiSelectMode(bool v) {
    setState(() => _isMultiSelectMode = v);
    _multiSelectNotifier.value = v;
    if (!v) {
      _prevSelectIndex = -1;
      _handleUpdateSelectedList([]);
    }
  }

  /// 进入多选：从列表「⋯ › 选择」进入时不选任何歌；从歌曲菜单「选择」进入时 [item] 作为第一首已选歌曲。
  void enterSelectMode([MusicInfo? item]) {
    if (_isMultiSelectMode) return;
    widget.onMuiltSelectMode();
    if (item == null) return;
    final index = _list.indexOf(item);
    if (index < 0) return;
    _prevSelectIndex = index;
    _handleUpdateSelectedList([item]);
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

  /// 首次挂载时恢复上次打开的列表；若桌面侧边栏已要求打开某个列表，则以当前列表为准
  /// （否则异步读到的旧 id 晚到会把刚打开的列表换掉）。
  void _restoreList(dynamic prevId) => _updateList(myListOpenedId.value != null ? listState.activeListId : prevId);

  /// 切换到列表 [id]：清空后异步读取歌曲与保存的滚动位置，渲染后恢复位置。
  /// 若有待执行的「定位到播放中歌曲」则优先滚到播放位置。旧请求晚到时以 [_currentListId] 为准丢弃。
  void _updateList(dynamic id) {
    if (legacyJsonEqual(_currentListId, id)) return;
    _isUpdatingList = true;
    setState(() {
      _list = [];
      _loaded = false;
    });
    _currentListId = id;
    _rowKeys.clear();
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

  /// 当前列表的歌曲有变动时重新读取，并清空选中。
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

  /// 定位到正在播放的歌曲：不在当前列表时先切换列表，并等列表加载完再滚动。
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
    _reorder.dispose();
    super.dispose();
  }

  // 首次恢复位置触发的那次滚动不记录，其余滚动实时保存列表位置。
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

  // 仿 JS Array.slice：支持负数下标。
  List<MusicInfo> _slice(List<MusicInfo> list, int start, int end) {
    final from = (start < 0 ? list.length + start : start).clamp(
      0,
      list.length,
    );
    final to = (end < 0 ? list.length + end : end).clamp(0, list.length);
    return to <= from ? [] : list.sublist(from, to);
  }

  /// 单选模式切换 [item] 的选中；连选模式从上次点击位置选到 [pressIndex]（含两端，反向时倒序）。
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

  /// 点击歌曲：多选模式下切换选中，否则从该位置播放当前列表。首页分页滑动未停稳时忽略。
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
        playMyList(listState.activeListId, index);
      }
    });
  }

  /// 桌面表格切换排序（只影响显示顺序）。
  void _setDesktopSort(DesktopTrackSort? sort) => setState(() => setDesktopTrackSort('mylist:${listState.activeListId}', sort));

  /// 桌面：⌘/Ctrl + 单击切换单首选中，Shift + 单击连选；尚未进入多选时先进入并选中这一首。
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

  /// 长按歌曲：弹出带预览的上下文菜单；多选模式下不响应（进入多选走「⋯ › 选择」）。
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
      Positioned.fill(
        child: ListenableBuilder(
          listenable: _reorder,
          builder: (context, _) => _buildList(context, renderList, onSelectAll, onMultiSelect, onShowMenu, isShowAlbumName, isShowInterval, selectedSet),
        ),
      ),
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
        // 「左右滑动切换标签页」默认关闭；打开后横向手势归分页，行左滑删除随之关闭
        final swipeEnabled = !_isMultiSelectMode && settingState.setting['common.homePageScroll'] != true;
        final canDrag = !_isMultiSelectMode;
        final view = _orderedList();
        final theme = context.theme;
        return KeyedRowsListView(
            padding: EdgeInsets.only(bottom: ChromeInset.bottomOf(context)),
            controller: _controller,
            rowKeys: rowKeysOf(view, _rowNum),
            extent: musicItemHeight,
            itemBuilder: (context, row) => Row(
              children: [
                for (
                  var i = row * _rowNum;
                  i < row * _rowNum + _rowNum && i < view.length;
                  i++
                )
                  _mobileRow(view[i], i, itemWidth, canDrag, swipeEnabled, theme, renderList, onSelectAll, onShowMenu, isShowAlbumName, isShowInterval, selectedSet),
              ],
            ),
          );
      },
    );
  }

  Widget _mobileRow(
    MusicInfo item,
    int i,
    double itemWidth,
    bool canDrag,
    bool swipeEnabled,
    MuseloTheme theme,
    List<MusicInfo> renderList,
    void Function(bool) onSelectAll,
    dynamic onShowMenu,
    bool isShowAlbumName,
    bool isShowInterval,
    Set<MusicInfo> selectedSet,
  ) {
    final id = '${item['id']}';
    MusicListItem itemView({bool interactive = true}) => MusicListItem(
          item: item,
          index: i,
          active: interactive && legacyJsonEqual(_activeIndex, i),
          isSelected: selectedSet.contains(item),
          width: itemWidth,
          isShowAlbumName: isShowAlbumName,
          isShowInterval: isShowInterval,
          onPress: interactive ? (item, index) => _handlePress(item, index, renderList, onSelectAll) : (_, _) {},
          selectMode: _isMultiSelectMode,
          showSource: _mixedSources,
          longPressMenu: !canDrag,
          onLongPress: (item, index, rect) => _handleLongPress(item, index, rect, isShowAlbumName),
          onShowMenu: interactive ? (item, index, anchor) => onShowMenu(item, index, anchor, null) : (_, _, _) {},
        );
    // 行尾左滑「移除」：多选模式或首页开启左右滑动分页时禁用，避免与分页抢横向手势。
    final swipe = IosSwipeActions(
      key: ValueKey(item['id']),
      enabled: swipeEnabled && _reorder.dragging == null,
      action: IosSwipeAction(
        label: i18n.t('list_remove'),
        onPress: () => music_action.handleRemove(_currentListId, item, const [], () {}),
      ),
      child: itemView(),
    );
    if (!canDrag) return swipe;
    final rowKey = _rowKeys.putIfAbsent(id, GlobalKey.new);
    return DragReorderItem(
      key: ValueKey('drag:$id'),
      group: _reorder,
      id: id,
      axis: _rowNum == 1 ? Axis.vertical : null,
      feedback: _dragFeedback(theme, itemWidth, itemView(interactive: false)),
      // 长按后没拖动就松手：弹出原来的长按菜单（带预览）。
      onLongPress: () {
        final ctx = rowKey.currentContext;
        _handleLongPress(item, i, ctx == null ? null : iosMenuAnchorOf(ctx), isShowAlbumName);
      },
      child: KeyedSubtree(key: rowKey, child: swipe),
    );
  }

  /// 拖动时跟随指针的行：不透明底色加阴影，浮在列表上方。
  Widget _dragFeedback(MuseloTheme theme, double width, Widget child) {
    final tokens = theme.tokens;
    return Container(
      width: width,
      height: musicItemHeight,
      decoration: BoxDecoration(
        color: Color.alphaBlend(tokens.surface, tokens.background.withValues(alpha: 1)),
        borderRadius: BorderRadius.circular(8),
        boxShadow: [BoxShadow(color: tokens.shadow, blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: child,
    );
  }
}

extension _DesktopTable on MusicListViewState {
  String get _sortKey => 'mylist:${listState.activeListId}';

  /// 桌面：固定表头 + 多列歌曲表格，表头不随列表滚动。
  ///
  /// 点表头可按标题 / 歌手 / 专辑 / 时长 / 文件名排序，只改显示顺序，不改列表数据（永久排序仍走「排序歌曲…」）。
  /// 排序状态下：双击按显示顺序作为临时列表播放，Shift 连选也按显示顺序；菜单拿到的仍是列表中的原始下标。
  Widget _buildDesktopTable(
    List<MusicInfo> renderList,
    void Function(bool) onSelectAll,
    dynamic onShowMenu,
    bool isShowInterval,
    Set<MusicInfo> selectedSet,
  ) {
    final sort = desktopTrackSortOf(_sortKey);
    final order = sort == null ? null : desktopTrackOrder(_list, sort);
    // 表头排序只改显示顺序，此时不能拖动（拖到的位置对不上列表里的真实顺序）。
    final canDrag = order == null && !_isMultiSelectMode;
    final view = order == null ? (canDrag ? _orderedList() : _list) : [for (final i in order) _list[i]];
    return LayoutBuilder(builder: (context, constraints) => DesktopTrackColumnsBuilder(builder: (context) {
      final columns = DesktopTrackColumns.of(constraints.maxWidth - desktopTableInset * 2, time: isShowInterval, table: 'mylist');
      return Column(children: [
        DesktopTrackHeader(
          columns: columns,
          sort: sort,
          onSort: _setDesktopSort,
        ),
        Expanded(
          child: KeyedRowsListView(
              padding: EdgeInsets.only(top: 4, bottom: ChromeInset.bottomOf(context)),
              controller: _controller,
              rowKeys: rowKeysOf(view, 1),
              extent: musicItemHeight,
              itemBuilder: (context, i) {
                final item = view[i];
                final original = order == null ? i : order[i];
                DesktopTrackRow rowView(bool isSupported, {bool interactive = true}) => DesktopTrackRow(
                      item: item,
                      index: i,
                      columns: columns,
                      active: order == null && interactive ? legacyJsonEqual(_activeIndex, i) : null,
                      showSource: _mixedSources,
                      dimmed: !isSupported,
                      selectMode: _isMultiSelectMode,
                      isSelected: interactive && selectedSet.contains(item),
                      onActivate: !interactive
                          ? () {}
                          : () => order == null
                              ? _handlePress(item, i, renderList, onSelectAll)
                              : _playSorted(item, i, view, onSelectAll),
                      onContextMenu: interactive ? (anchor) => onShowMenu(item, original, anchor, null) : (_) {},
                      onMore: interactive ? (anchor) => onShowMenu(item, original, anchor, null) : (_) {},
                      onModifierTap: interactive ? (range) => _handleModifierTap(item, i, range, view) : null,
                      rows: interactive ? view : null,
                      onSelectionContextMenu: interactive ? widget.onShowSelectionMenu : null,
                    );
                final row = KeyedSubtree(
                  key: ValueKey(item['id']),
                  child: AssertApiSupportBuilder(
                    source: item.source,
                    builder: (context, isSupported) => rowView(isSupported),
                  ),
                );
                // 表头排序时不能拖动：拖了就提示原因，并可一键恢复原顺序。
                if (!canDrag) return order != null && !_isMultiSelectMode ? _SortedDragHint(onRestore: () => _setDesktopSort(null), child: row) : row;
                final id = '${item['id']}';
                return DragReorderItem(
                  key: ValueKey('drag:$id'),
                  group: _reorder,
                  id: id,
                  axis: Axis.vertical,
                  feedback: _dragFeedback(context.theme, constraints.maxWidth - desktopTableInset * 2, rowView(true, interactive: false)),
                  child: row,
                );
              },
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
    // 用当前显示顺序替换播放队列；队列本身排序后再点歌也遵循新顺序。
    playWholeList(view, index, key: 'sorted__${listState.activeListId}');
  }
}

/// 按表头排序时包在每行外面：按住主键拖动超过一小段距离就提示「排序中不能拖动」，提示带「恢复原顺序」按钮。
/// 用 [Listener] 观察指针，不参与手势竞争，单击、双击、右键照常。
class _SortedDragHint extends StatefulWidget {
  const _SortedDragHint({required this.onRestore, required this.child});

  final VoidCallback onRestore;
  final Widget child;

  @override
  State<_SortedDragHint> createState() => _SortedDragHintState();
}

class _SortedDragHintState extends State<_SortedDragHint> {
  Offset? _down;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (e) => _down = e.buttons == kPrimaryButton ? e.position : null,
        onPointerMove: (e) {
          final down = _down;
          if (down == null || (e.position - down).distance < 12) return;
          _down = null;
          toastWithAction(context.t('list_sorted_drag_tip'), context.t('desktop_sort_default'), widget.onRestore);
        },
        onPointerUp: (_) => _down = null,
        onPointerCancel: (_) => _down = null,
        child: widget.child,
      );
}

/// 列表为空时的占位：图标 + 标题 + 一行说明（iOS 空状态版式）。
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
