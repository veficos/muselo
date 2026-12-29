import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';

import '../../../../../../components/ios/ios_states.dart';
import '../../../../../../components/common/keyed_rows.dart';
import '../../../../../../components/common/list_end_reached.dart';
import '../../../../../../components/common/native_pull_refresh.dart';
import '../../../../../../utils/pixel_ratio.dart';
import 'list_item.dart';
import '../../../../../../components/glass/chrome_inset.dart';

/// 列表加载状态：'loading' | 'refreshing' | 'end' | 'error' | 'idle'。
typedef SonglistStatus = String;

/// 歌单网格列表：自适应列数、下拉刷新、滚到底自动加载更多，底部按状态显示加载中 / 已到底 / 失败重试。
class SonglistListView extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  final void Function(Map<String, dynamic> item, int index) onOpenDetail;
  const SonglistListView({
    super.key,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onOpenDetail,
  });
  @override
  State<SonglistListView> createState() => SonglistListViewState();
}

  // 滚到距底部 60% 视口以内且状态为 idle 时触发加载更多；列表或状态变化后重新检查一次。
class SonglistListViewState extends State<SonglistListView> {
  final _scrollController = ScrollController();
  late final _endReached = ListEndReached(
    controller: _scrollController,
    threshold: 0.6,
    canLoad: () => _status == 'idle',
    onLoadMore: () => widget.onLoadMore(),
  );
  List<Map<String, dynamic>> _list = [];
  bool _showSource = false;
  SonglistStatus _status = 'idle';

  void setList(List<Map<String, dynamic>> list, [bool showSource = false]) {
    if (!mounted) return;
    setState(() {
      _list = list;
      _showSource = showSource;
    });
    _endReached.schedule();
  }

  void setStatus(SonglistStatus value) {
    if (!mounted) return;
    setState(() => _status = value);
    _endReached.schedule();
  }

  @override
  void dispose() {
    _endReached.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Widget? _footer() {
    if (_status != 'loading' && _status != 'end' && _status != 'error') return null;
    return IosListFooter(
      loading: _status == 'loading',
      end: _status == 'end',
      error: _status == 'error',
      onRetry: widget.onLoadMore,
    );
  }

  Widget _row(int row, int columns, double itemWidth) => Padding(
    padding: EdgeInsets.symmetric(horizontal: scaleSizeW(10)),
    child: _SonglistRow(
      children: [
        for (var i = row * columns; i < row * columns + columns; i++)
          if (i < _list.length)
            SonglistListItem(
              key: ValueKey(_list[i]['id']),
              item: _list[i],
              index: i,
              width: itemWidth,
              showSource: _showSource,
              onPress: widget.onOpenDetail,
            )
          else
            // 末行不满时用空占位，保持各列宽度与间距一致
            SonglistListItem(
              item: const {},
              index: -1,
              width: itemWidth,
              showSource: false,
              onPress: (_, _) {},
            ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      if (width <= 0) return const SizedBox.expand();
      // 列数：按最小宽度 110 + 间距估算（最多 10 列），至少 2 列。
      final minWidth = scaleSizeW(110);
      final gap = scaleSizeW(20);
      var n = width / (minWidth + gap);
      if (n > 10) n = 10;
      final computedItemWidth = ((width - gap) / n).floorToDouble();
      final columns = max((width / computedItemWidth).floor(), 2);
      final itemWidth = (width - gap) / columns;
      final top = ChromeTopInset.topOf(context);
      return NativePullRefresh(
        onRefresh: widget.onRefresh,
        edgeOffset: top,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: _endReached.onMetrics,
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (top > 0) SliverToBoxAdapter(child: SizedBox(height: top)),
              SliverList(
                delegate: keyedRowsDelegate(
                  rowKeys: rowKeysOf(_list, columns),
                  itemBuilder: (context, row) => _row(row, columns, itemWidth),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: scaleSizeW(10)),
                  child: _footer() ?? const SizedBox.shrink(),
                ),
              ),
              const SliverChromeBottomSpacer(),
            ],
          ),
        ),
      );
    },
  );
}

/// 一行歌单：子项按自身宽度排开，剩余空间（可为负）平均分到两端与各项之间。
class _SonglistRow extends MultiChildRenderObjectWidget {
  const _SonglistRow({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSonglistRow();
}

class _SonglistParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderSonglistRow extends RenderBox
    with
        ContainerRenderObjectMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        >,
        RenderBoxContainerDefaultsMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        > {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! ContainerBoxParentData<RenderBox>) {
      child.parentData = _SonglistParentData();
    }
  }

  @override
  void performLayout() {
    var totalWidth = 0.0;
    var height = 0.0;
    var child = firstChild;
    while (child != null) {
      child.layout(const BoxConstraints(), parentUsesSize: true);
      totalWidth += child.size.width;
      height = max(height, child.size.height);
      child = childAfter(child);
    }
    size = constraints.constrain(Size(constraints.maxWidth, height));
    final gap = (size.width - totalWidth) / (childCount + 1);
    var x = gap;
    child = firstChild;
    while (child != null) {
      (child.parentData! as ContainerBoxParentData<RenderBox>).offset = Offset(
        x,
        0,
      );
      x += child.size.width + gap;
      child = childAfter(child);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
