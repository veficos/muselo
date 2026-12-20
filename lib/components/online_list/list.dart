import 'package:flutter/widgets.dart';

import '../../config/constant.dart' show ListIds;
import '../../config/global_data.dart';
import '../../core/list.dart' show setTempList;
import '../../core/player/player.dart' show playList;
import '../../store/setting/hook.dart';
import '../../store/setting/state.dart';
import '../../utils/tools.dart';
import '../common/view_clipping.dart';
import '../common/virtualized_list.dart';
import '../common/list_end_reached.dart';
import '../common/native_pull_refresh.dart';
import '../ios/ios_states.dart';
import '../common/scroll_to_top_button.dart';
import 'list_action.dart';
import 'list_item.dart';
import 'multiple_mode_bar.dart';
import '../../utils/frame.dart';
import '../glass/chrome_inset.dart';
import '../../desktop/song_table.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;

/// 'loading' | 'refreshing' | 'end' | 'error' | 'idle'
typedef ListStatus = String;

class OnlineListView extends StatefulWidget {
  /// 歌曲菜单：[anchor] 为「⋯」或整行的屏幕矩形；长按时带 [preview]（上下文菜单）。
  final void Function(Map<String, dynamic> musicInfo, int index, Rect? anchor, Widget? preview) onShowMenu;

  /// 桌面：右键的行属于多行高亮选中时的菜单，作用于整组选中（按显示顺序）。
  final void Function(List<Map<String, dynamic>> selection, Rect anchor)? onShowSelectionMenu;
  final VoidCallback onMuiltSelectMode;
  final void Function(bool isAll) onSelectAll;

  /// 选中歌曲数变化（多选栏显示已选数、按钮是否可用）。
  final void Function(int count)? onSelectionChanged;
  final Future<void> Function()? onRefresh;
  final VoidCallback onLoadMore;
  final void Function(int index)? onPlayList;
  final double? progressViewOffset;
  final Widget? listHeader;
  final bool checkHomePagerIdle;
  final String? rowType;
  final bool showRank;

  /// false 时不显示时长（排行榜），否则跟随设置「显示歌曲时长」。
  final bool showInterval;

  /// 多选顶栏额外让出的顶部高度（列表铺到状态栏下面时）。
  final double selectBarTopInset;
  const OnlineListView({
    super.key,
    required this.onShowMenu,
    this.onShowSelectionMenu,
    required this.onMuiltSelectMode,
    required this.onSelectAll,
    this.onSelectionChanged,
    this.onRefresh,
    required this.onLoadMore,
    this.onPlayList,
    this.progressViewOffset,
    this.listHeader,
    this.checkHomePagerIdle = false,
    this.rowType,
    this.showRank = false,
    this.showInterval = true,
    this.selectBarTopInset = 0,
  });
  @override
  State<OnlineListView> createState() => OnlineListViewState();
}

class OnlineListViewState extends State<OnlineListView> {
  final scrollController = NativeClippingScrollController();

  late final ListEndReached _endReached;
  List<Map<String, dynamic>> _currentList = [];
  bool _showSource = false;
  bool _isMultiSelectMode = false;
  SelectMode _selectMode = 'single';
  int _prevSelectIndex = -1;
  List<Map<String, dynamic>> _selectedList = [];
  bool _visibleMultiSelect = false;
  ListStatus _status = 'idle';
  late final RowInfo _rowInfo = getRowInfo(widget.rowType ?? 'full');

  void setList(
    List<Map<String, dynamic>> list,
    bool isAppend,
    bool showSource,
  ) {
    setState(() {
      _currentList = list;
      _showSource = showSource;
      if (!isAppend && _selectedList.isNotEmpty) _selectedList = [];
    });
    widget.onSelectionChanged?.call(_selectedList.length);
    if (!isAppend) _endReached.reset();
    _endReached.schedule();
  }

  void setIsMultiSelectMode(bool v) {
    _isMultiSelectMode = v;
    if (!v) {
      _prevSelectIndex = -1;
      _handleUpdateSelectedList([]);
    }
    setState(() => _visibleMultiSelect = v);
  }

  void setSelectMode(SelectMode mode) => _selectMode = mode;

  /// 从菜单「选择」进入多选：[item] 给出时它就是第一首已选歌曲。
  void enterSelectMode([Map<String, dynamic>? item]) {
    if (_isMultiSelectMode) return;
    widget.onMuiltSelectMode();
    if (item == null) return;
    final index = _currentList.indexOf(item);
    if (index < 0) return;
    _prevSelectIndex = index;
    _handleUpdateSelectedList([item]);
  }

  void selectAll(bool isAll) {
    setState(() => _selectedList = isAll ? [..._currentList] : []);
    widget.onSelectionChanged?.call(_selectedList.length);
  }

  List<Map<String, dynamic>> getSelectedList() => _selectedList;

  /// 桌面表格的列宽类型：排行榜（名次、没有时长）与歌单 / 搜索结果的列不同，列宽分开记住。
  String get _desktopTable => widget.showRank ? 'chart' : 'online';
  void setStatus(ListStatus val) {
    setState(() => _status = val);
    if (val == 'refreshing') _endReached.reset();
    _endReached.schedule();
  }

  void _handleUpdateSelectedList(
    List<Map<String, dynamic>> newList, {
    List<Map<String, dynamic>>? renderList,
    void Function(bool)? onSelectAll,
  }) {
    final list = renderList ?? _currentList;
    final notify = onSelectAll ?? widget.onSelectAll;
    if (_selectedList.isNotEmpty && newList.length == list.length) {
      notify(true);
    } else if (_selectedList.length == list.length) {
      notify(false);
    }
    setState(() => _selectedList = newList);
    widget.onSelectionChanged?.call(newList.length);
  }

  List<Map<String, dynamic>> _slice(
    List<Map<String, dynamic>> list,
    int start,
    int end,
  ) {
    final from = (start < 0 ? list.length + start : start).clamp(
      0,
      list.length,
    );
    final to = (end < 0 ? list.length + end : end).clamp(0, list.length);
    return to <= from ? [] : list.sublist(from, to);
  }

  void _handleSelect(
    Map<String, dynamic> item,
    int pressIndex,
    List<Map<String, dynamic>> renderList,
    void Function(bool) onSelectAll,
  ) {
    List<Map<String, dynamic>> newList;
    if (_selectMode == 'single') {
      _prevSelectIndex = pressIndex;
      final index = _selectedList.indexOf(item);
      newList = [..._selectedList];
      if (index < 0) {
        newList.add(item);
      } else {
        newList.removeAt(index);
      }
    } else {
      if (_selectedList.isNotEmpty) {
        final prevIndex = _prevSelectIndex;
        final currentIndex = pressIndex;
        if (prevIndex == currentIndex) {
          newList = [];
        } else if (currentIndex > prevIndex) {
          newList = _slice(renderList, prevIndex, currentIndex + 1);
        } else {
          newList = _slice(
            renderList,
            currentIndex,
            prevIndex + 1,
          ).reversed.toList();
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
    Map<String, dynamic> item,
    int index,
    List<Map<String, dynamic>> renderList,
    void Function(bool) onSelectAll,
    bool checkHomePagerIdle,
    void Function(int)? onPlayList,
  ) {
    requestAnimationFrame(() {
      if (checkHomePagerIdle && !muselo.homePagerIdle) return;
      if (_isMultiSelectMode) {
        _handleSelect(item, index, renderList, onSelectAll);
      } else if (settingState.setting['list.isClickPlayList'] == true &&
          onPlayList != null) {
        onPlayList(index);
      } else {
        handlePlay(renderList[index]);
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// 长按歌曲：弹出带预览的上下文菜单（多选模式下不响应）。进入多选改由菜单里的「选择」。
  void _handleLongPress(Map<String, dynamic> item, int index, Rect? rowRect, bool isShowAlbumName) {
    if (_isMultiSelectMode || rowRect == null) return;
    widget.onShowMenu(
      item,
      index,
      rowRect,
      OnlineListItemPreview(item: item, index: index, showRank: widget.showRank, showSource: _showSource, isShowAlbumName: isShowAlbumName),
    );
  }

  /// 桌面：⌘/Ctrl + 单击加选 / 取消，Shift + 单击连选；不在多选模式时先进入多选并选中这一首。
  /// 桌面表格的排序（点表头切换）；只在本页内有效。
  DesktopTrackSort? _desktopSort;

  /// 排序后双击：多选时按显示顺序选择；「点击播放整个列表」时按显示顺序作为临时列表播放，否则只播这一首。
  void _playSorted(
    Map<String, dynamic> item,
    int index,
    List<Map<String, dynamic>> view,
    void Function(bool) onSelectAll,
    void Function(int)? onPlayList,
  ) {
    if (_isMultiSelectMode) {
      _handleSelect(item, index, view, onSelectAll);
    } else if (settingState.setting['list.isClickPlayList'] == true && onPlayList != null) {
      setTempList('sorted__online', view).then((_) => playList(ListIds.temp, index));
    } else {
      handlePlay(item);
    }
  }

  void _handleModifierTap(Map<String, dynamic> item, int index, bool range, [List<Map<String, dynamic>>? renderList]) {
    if (!_isMultiSelectMode) {
      enterSelectMode(item);
      return;
    }
    final prev = _selectMode;
    _selectMode = range ? 'range' : 'single';
    _handleSelect(item, index, renderList ?? _currentList, widget.onSelectAll);
    _selectMode = prev;
  }

  @override
  void initState() {
    super.initState();
    _endReached = ListEndReached(
      controller: scrollController,
      itemCount: () => (_currentList.length / (_rowInfo.rowNum ?? 1)).ceil(),
      canLoad: () => _status == 'idle',
      onLoadMore: () => widget.onLoadMore(),
    );
  }

  @override
  void dispose() {
    _endReached.dispose();
    scrollController.dispose();
    super.dispose();
  }

  Widget _footer(BuildContext context) {
    if (_status == 'refreshing') return const SizedBox.shrink();
    return IosListFooter(
      loading: _status == 'loading',
      end: _status == 'end',
      error: _status == 'error',
      onRetry: widget.onLoadMore,
    );
  }

  @override
  Widget build(BuildContext context) {
    final renderList = _currentList;
    final onSelectAll = widget.onSelectAll;
    final checkHomePagerIdle = widget.checkHomePagerIdle;
    final onPlayList = widget.onPlayList;
    final cols = _rowInfo.rowNum ?? 1;
    final content = ViewClippingViewport(
      scrollController: scrollController,
      child: SettingValueBuilder<bool>(
        settingKey: 'list.isShowAlbumName',
        builder: (context, isShowAlbumName) => SettingValueBuilder<bool>(
          settingKey: 'list.isShowInterval',
          builder: (context, isShowInterval) {
            // 桌面表头排序只改变显示顺序（已加载的部分）；菜单与名次仍用原始序号。
            final order = isDesktopPlatform && _desktopSort != null ? desktopTrackOrder(_currentList, _desktopSort) : null;
            final view = order == null ? _currentList : [for (final i in order) _currentList[i]];
            Widget desktopItem(int i, DesktopTrackColumns columns) {
              final it = view[i];
              final original = order == null ? i : order[i];
              return DesktopTrackRow(
                key: ValueKey(it['id']),
                item: it,
                index: i,
                number: original + 1,
                columns: columns,
                rank: widget.showRank,
                showSource: _showSource,
                quality: qualityTag(context, it),
                selectMode: _visibleMultiSelect,
                isSelected: _selectedList.contains(it),
                onActivate: () => order == null
                    ? _handlePress(it, i, renderList, onSelectAll, checkHomePagerIdle, onPlayList)
                    : _playSorted(it, i, view, onSelectAll, onPlayList),
                onContextMenu: (anchor) => widget.onShowMenu(it, original, anchor, null),
                onMore: (anchor) => widget.onShowMenu(it, original, anchor, null),
                onModifierTap: (range) => _handleModifierTap(it, i, range, view),
                rows: view,
                onSelectionContextMenu: widget.onShowSelectionMenu,
              );
            }
            Widget item(int i) => OnlineListItem(
              key: ValueKey(_currentList[i]['id']),
              item: _currentList[i],
              index: i,
              showSource: _showSource,
              showRank: widget.showRank,
              onPress: (item, index) => _handlePress(
                item,
                index,
                renderList,
                onSelectAll,
                checkHomePagerIdle,
                onPlayList,
              ),
              onLongPress: (item, index, rect) => _handleLongPress(item, index, rect, isShowAlbumName),
              onShowMenu: (item, index, anchor) => widget.onShowMenu(item, index, anchor, null),
              isSelected: _selectedList.contains(_currentList[i]),
              selectMode: _visibleMultiSelect,
              isShowAlbumName: isShowAlbumName,
              isShowInterval: widget.showInterval && isShowInterval,
            );
            final list = NotificationListener<ScrollMetricsNotification>(
              onNotification: _endReached.onMetrics,
              child: VirtualListScrollEvents(
                child: CustomScrollView(
                  controller: scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    // 多选栏浮在列表顶部：留出它的高度，第一首歌不会被挡住。
                    if (_visibleMultiSelect)
                      SliverToBoxAdapter(
                        child: SizedBox(height: multiSelectBarHeight + widget.selectBarTopInset),
                      ),
                    if (widget.listHeader != null)
                      SliverToBoxAdapter(
                        child: ViewClippingCell(child: widget.listHeader!),
                      ),
                    if (isDesktopPlatform)
                      SliverLayoutBuilder(builder: (context, c) => DesktopTrackColumnsBuilder(builder: (context) {
                        final columns = DesktopTrackColumns.of(c.crossAxisExtent - desktopTableInset * 2, time: widget.showInterval && isShowInterval, table: _desktopTable);
                        return SliverMainAxisGroup(slivers: [
                          SliverToBoxAdapter(
                            child: DesktopTrackHeader(
                              columns: columns,
                              rank: widget.showRank,
                              sort: _desktopSort,
                              onSort: (s) => setState(() => _desktopSort = s),
                              timeAvailable: widget.showInterval,
                            ),
                          ),
                          VirtualizedSliverList(
                            extent: onlineListItemHeight,
                            endThreshold: 0.5,
                            onWindowChanged: _endReached.schedule,
                            delegate: virtualListDelegate(
                              rowKeys: virtualListRowKeys(view, 1),
                              itemBuilder: (context, i) => ViewClippingCell(child: desktopItem(i, columns)),
                            ),
                          ),
                        ]);
                      }))
                    else
                    VirtualizedSliverList(
                      extent: onlineListItemHeight,
                      endThreshold: 0.5,
                      onWindowChanged: _endReached.schedule,
                      delegate: virtualListDelegate(
                        rowKeys: virtualListRowKeys(_currentList, cols),
                        itemBuilder: (context, i) {
                          if (cols == 1)
                            return ViewClippingCell(child: item(i));
                          return Row(
                            children: [
                              for (var c = 0; c < cols; c++)
                                Expanded(
                                  child: i * cols + c < _currentList.length
                                      ? ViewClippingCell(
                                          child: item(i * cols + c),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                    if (_status != 'refreshing')
                      SliverToBoxAdapter(
                        child: ViewClippingCell(child: _footer(context)),
                      ),
                    const SliverChromeBottomSpacer(),
                  ],
                ),
              ),
            );
            if (widget.onRefresh == null) return list;
            return NativePullRefresh(
              edgeOffset: widget.progressViewOffset ?? 0,
              onRefresh: widget.onRefresh!,
              child: list,
            );

          },
        ),
      ),
    );
    return Stack(children: [
      Positioned.fill(child: content),
      ScrollToTopButton(controller: scrollController, hidden: _visibleMultiSelect),
    ]);
  }
}
