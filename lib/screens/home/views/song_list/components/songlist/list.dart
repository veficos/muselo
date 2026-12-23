import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import '../../../../../../utils/songlist_commit_batch.dart';

import '../../../../../../components/ios/ios_states.dart';
import '../../../../../../components/common/native_pull_refresh.dart';
import '../../../../../../components/common/songlist_window_owner.dart';
import '../../../../../../utils/pixel_ratio.dart';
import 'list_item.dart';
import '../../../../../../components/glass/chrome_inset.dart';

final _scrollClock = Stopwatch()..start();

/// Layout reports geometry during performLayout, where no state may change.
/// Deliver the latest payload of each event at the start of the next frame,
/// inside one songlist commit batch.
class _LayoutEvents {
  _LayoutEvents(this._deliver);
  final void Function(String event, Map<String, dynamic> payload) _deliver;
  final _pending = <String, Map<String, dynamic>>{};
  bool _scheduled = false, _closed = false;

  void post(String event, Map<String, dynamic> payload) {
    if (_closed) return;
    _pending.remove(event);
    _pending[event] = payload;
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _scheduled = false;
      if (_closed) return;
      final batch = Map.of(_pending);
      _pending.clear();
      runSonglistEventBatch(() {
        for (final entry in batch.entries) {
          try {
            _deliver(entry.key, entry.value);
          } catch (error, stack) {
            FlutterError.reportError(FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'songlist',
              context: ErrorDescription('while dispatching a layout event'),
            ));
          }
        }
      });
    });
  }

  void dispose() {
    _closed = true;
    _pending.clear();
  }
}

/// 'loading' | 'refreshing' | 'end' | 'error' | 'idle'
typedef SonglistStatus = String;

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

class SonglistListViewState extends State<SonglistListView> {
  final _body = GlobalKey<_SonglistBodyState>();
  List<Map<String, dynamic>> _list = [];
  bool _showSource = false;
  SonglistStatus _status = 'idle';
  void setList(List<Map<String, dynamic>> list, [bool showSource = false]) {
    _list = list;
    _showSource = showSource;
    _body.currentState?.setList(list, showSource);
  }

  void setStatus(SonglistStatus value) {
    if (!mounted) return;
    _status = value;
    _body.currentState?.setStatus(value);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) => _SonglistBody(
      key: _body,
      initialList: _list,
      initialShowSource: _showSource,
      initialStatus: _status,
      ancestorScope: (context as Element).buildScope,
      onRefresh: widget.onRefresh,
      onLoadMore: widget.onLoadMore,
      onOpenDetail: widget.onOpenDetail,
    ),
  );
}

class _SonglistBody extends StatefulWidget {
  final List<Map<String, dynamic>> initialList;
  final bool initialShowSource;
  final SonglistStatus initialStatus;
  final BuildScope ancestorScope;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  final void Function(Map<String, dynamic>, int) onOpenDetail;
  const _SonglistBody({
    super.key,
    required this.initialList,
    required this.initialShowSource,
    required this.initialStatus,
    required this.ancestorScope,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onOpenDetail,
  });
  @override
  State<_SonglistBody> createState() => _SonglistBodyState();
}

class _SonglistBodyState extends State<_SonglistBody> {
  late List<Map<String, dynamic>> _list = widget.initialList;
  late bool _showSource = widget.initialShowSource;
  late SonglistStatus _status = widget.initialStatus;
  double _reportedWidth = 0;

  void setList(List<Map<String, dynamic>> list, [bool showSource = false]) {
    setState(() {
      _list = list;
      _showSource = showSource;
    });
    _commitImperativeWidgets();
  }

  void setStatus(SonglistStatus val) {
    if (!mounted) return;
    setState(() => _status = val);
    _commitImperativeWidgets();
  }

  void _commitImperativeWidgets() =>
      requestSonglistWidgetCommit(_reconcileWidgets);

  void _reconcileWidgets() {
    if (!mounted) return;
    final element = context as Element;
    if (identical(element.buildScope, widget.ancestorScope)) {
      throw StateError(
        'Songlist imperative commit requires its isolated LayoutBuilder BuildScope',
      );
    }
    element.owner!.buildScope(element);
  }

  void _onOuterSize(Size size) {
    if (!mounted || size.width == _reportedWidth) return;
    setState(() => _reportedWidth = size.width);
    _commitImperativeWidgets();
  }

  @override
  void dispose() {
    cancelSonglistWidgetCommit(_reconcileWidgets);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = _reportedWidth;
    Widget child = const SizedBox.expand();
    if (width > 0) {
      final minWidth = scaleSizeW(110);
      final gap = scaleSizeW(20);
      var n = width / (minWidth + gap);
      if (n > 10) n = 10;
      final computedItemWidth = ((width - gap) / n).floorToDouble();
      final num = max((width / computedItemWidth).floor(), 2);
      child = _SonglistViewport(
        key: ValueKey<String>(num.toString()),
        columns: num,
        itemWidth: (width - gap) / num,
        requestWidgetCommit: _commitImperativeWidgets,
        list: _list,
        showSource: _showSource,
        status: _status,
        onRefresh: widget.onRefresh,
        onLoadMore: widget.onLoadMore,
        onOpenDetail: widget.onOpenDetail,
      );
    }
    return _SonglistOuterLayout(onSize: _onOuterSize, child: child);
  }
}

class _SonglistOuterLayout extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onSize;
  const _SonglistOuterLayout({required this.onSize, required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _OuterLayoutBox(onSize);
  @override
  void updateRenderObject(
    BuildContext context,
    covariant _OuterLayoutBox renderObject,
  ) {
    renderObject.onSize = onSize;
  }
}

class _OuterLayoutBox extends RenderProxyBox {
  ValueChanged<Size> onSize;
  Size? _observedSize;
  late final _LayoutEvents _events = _LayoutEvents((_, payload) {
    if (attached) {
      onSize(
        Size(
          (payload['width'] as num).toDouble(),
          (payload['height'] as num).toDouble(),
        ),
      );
    }
  });
  _OuterLayoutBox(this.onSize);
  @override
  void dispose() {
    _events.dispose();
    super.dispose();
  }

  @override
  void performLayout() {
    super.performLayout();
    if (size == _observedSize) return;
    final measured = size;
    _observedSize = measured;
    _events.post('outer-layout', {
      'width': measured.width,
      'height': measured.height,
    });
  }
}

class _SonglistViewport extends StatefulWidget {
  final int columns;
  final double itemWidth;
  final VoidCallback requestWidgetCommit;
  final List<Map<String, dynamic>> list;
  final bool showSource;
  final SonglistStatus status;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  final void Function(Map<String, dynamic>, int) onOpenDetail;
  const _SonglistViewport({
    super.key,
    required this.columns,
    required this.itemWidth,
    required this.requestWidgetCommit,
    required this.list,
    required this.showSource,
    required this.status,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onOpenDetail,
  });
  @override
  State<_SonglistViewport> createState() => _SonglistViewportState();
}

class _SonglistViewportState extends State<_SonglistViewport> {
  final _scrollController = ScrollController(keepScrollOffset: false);
  late final SonglistWindowOwner _window;
  late final _LayoutEvents _events;
  bool _commitScheduled = false;
  double? _lastViewport;
  double _lastOffset = 0;

  /// 浮动顶栏占用的高度（见 [ChromeTopInset]）。窗口按内容坐标计算，滚动位置要减去它。
  double _top = 0;
  int get _rowCount => (widget.list.length / widget.columns).ceil();
  List<String> get _rowKeys => List.generate(
    _rowCount,
    (row) => [
      for (var column = 0; column < widget.columns; column++)
        if (row * widget.columns + column < widget.list.length)
          widget.list[row * widget.columns + column]['id'].toString()
        else
          'white__${row * widget.columns + column - widget.list.length}',
    ].join(':'),
  );

  @override
  void initState() {
    super.initState();
    _window = SonglistWindowOwner(
      keys: _rowKeys,
      requestCommit: () {
        if (mounted) {
          setState(() {});
          widget.requestWidgetCommit();
        }
      },
      onEndReached: () {
        if (widget.status == 'idle') widget.onLoadMore();
      },
    );
    _events = _LayoutEvents(_deliver);
    _scrollController.addListener(_scroll);
  }

  void _deliver(String event, Map<String, dynamic> payload) {
    if (!mounted) return;
    if (event.startsWith('cell:')) {
      _window.onCell(
        payload['index'] as int,
        payload['key'] as String,
        (payload['length'] as num).toDouble(),
        (payload['offset'] as num).toDouble(),
      );
    } else if (event == 'content') {
      _window.onContent((payload['length'] as num).toDouble());
    } else if (event == 'viewport') {
      _window.onViewport((payload['length'] as num).toDouble());
    } else if (event == 'scroll') {
      _window.onScroll(
        (payload['offset'] as num).toDouble(),
        (payload['length'] as num).toDouble(),
        payload['timestamp'] as num,
      );
    }
  }

  void _scroll() {
    if (!_scrollController.hasClients ||
        !_scrollController.position.hasContentDimensions) {
      return;
    }
    final p = _scrollController.position;
    if (_lastOffset == p.pixels) return;
    _lastOffset = p.pixels;
    _events.post('scroll', {
      'offset': max(0.0, p.pixels - _top),
      'length': p.viewportDimension,
      'timestamp': _scrollClock.elapsedMicroseconds / 1000.0,
    });
  }

  bool _metrics(ScrollMetricsNotification event) {
    if (event.metrics.axis == Axis.vertical &&
        _lastViewport != event.metrics.viewportDimension) {
      _lastViewport = event.metrics.viewportDimension;
      _events.post('viewport', {'length': event.metrics.viewportDimension});
    }
    return false;
  }

  void _didCommit() {
    if (_commitScheduled) return;
    _commitScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _commitScheduled = false;
      if (mounted) _window.didCommit();
    });
  }

  @override
  void didUpdateWidget(covariant _SonglistViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    _window.updateData(_rowKeys);
    _didCommit();
  }

  @override
  void dispose() {
    _events.dispose();
    _window.dispose();
    _scrollController.removeListener(_scroll);
    _scrollController.dispose();
    super.dispose();
  }

  Widget? _footer(BuildContext context) {
    final status = widget.status;
    if (status != 'loading' && status != 'end' && status != 'error') return null;
    return IosListFooter(
      loading: status == 'loading',
      end: status == 'end',
      error: status == 'error',
      onRetry: widget.onLoadMore,
    );
  }

  Widget _row(int row, String key) => _WindowRow(
    key: ValueKey<String>(key),
    index: row,
    rowKey: key,
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: scaleSizeW(10)),
      child: _SonglistRow(
        children: [
          for (var i = 0; i < widget.columns; i++)
            if (row * widget.columns + i < widget.list.length)
              SonglistListItem(
                key: ValueKey(widget.list[row * widget.columns + i]['id']),
                item: widget.list[row * widget.columns + i],
                index: row * widget.columns + i,
                width: widget.itemWidth,
                showSource: widget.showSource,
                onPress: widget.onOpenDetail,
              )
            else
              SonglistListItem(
                item: const {},
                index: -1,
                width: widget.itemWidth,
                showSource: false,
                onPress: (_, _) {},
              ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_window.commitPending()) _didCommit();
    _top = ChromeTopInset.topOf(context);
    final keys = _window.keys;
    final children = <Widget>[];
    var row = 0;
    while (row < keys.length) {
      if (_window.renders(row)) {
        children.add(_row(row, keys[row]));
        row++;
      } else {
        final first = row;
        final next = _window.window.first > row
            ? _window.window.first
            : keys.length;
        row = next.clamp(first + 1, keys.length);
        var last = row - 1;
        if (row == keys.length) {
          last = last.clamp(
            first - 1,
            _window.metrics.highestMeasuredIndex.clamp(first - 1, last),
          );
        }
        final firstMetrics = _window.metrics.approximate(first, keys);
        final lastMetrics = _window.metrics.approximate(last, keys);
        final length =
            lastMetrics.offset + lastMetrics.length - firstMetrics.offset;
        children.add(
          SizedBox(key: ValueKey('spacer-$first'), height: max(0, length)),
        );
      }
    }
    children.add(
      Padding(
        padding: EdgeInsets.symmetric(horizontal: scaleSizeW(10)),
        child: _footer(context) ?? const SizedBox.shrink(),
      ),
    );
    return NativePullRefresh(
      onRefresh: widget.onRefresh,
      edgeOffset: _top,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _metrics,
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (_top > 0) SliverToBoxAdapter(child: SizedBox(height: _top)),
            SliverToBoxAdapter(
              child: _WindowContent(events: _events, children: children),
            ),
            const SliverChromeBottomSpacer(),
          ],
        ),
      ),
    );
  }
}

class _WindowRow extends SingleChildRenderObjectWidget {
  final int index;
  final String rowKey;
  const _WindowRow({
    super.key,
    required this.index,
    required this.rowKey,
    required super.child,
  });
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _WindowRowBox(index, rowKey);
  @override
  void updateRenderObject(
    BuildContext context,
    covariant _WindowRowBox renderObject,
  ) {
    renderObject.index = index;
    renderObject.rowKey = rowKey;
  }
}

class _WindowRowBox extends RenderProxyBox {
  int index;
  String rowKey;
  _WindowRowBox(this.index, this.rowKey);
}

class _WindowContent extends MultiChildRenderObjectWidget {
  final _LayoutEvents events;
  const _WindowContent({required this.events, required super.children});
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _WindowContentBox(events);
  @override
  void updateRenderObject(
    BuildContext context,
    covariant _WindowContentBox renderObject,
  ) {
    renderObject.events = events;
  }
}

class _WindowContentParentData extends ContainerBoxParentData<RenderBox> {}

class _WindowContentBox extends RenderBox
    with
        ContainerRenderObjectMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        >,
        RenderBoxContainerDefaultsMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        > {
  _LayoutEvents events;
  final _cellGeometry = <String, (int, double, double)>{};
  double? _contentLength;
  _WindowContentBox(this.events);
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! ContainerBoxParentData<RenderBox>) {
      child.parentData = _WindowContentParentData();
    }
  }

  @override
  void performLayout() {
    var y = 0.0;
    RenderBox? child = firstChild;
    while (child != null) {
      child.layout(
        BoxConstraints.tightFor(width: constraints.maxWidth),
        parentUsesSize: true,
      );
      (child.parentData! as ContainerBoxParentData<RenderBox>).offset = Offset(
        0,
        y,
      );
      if (child is _WindowRowBox) {
        final geometry = (child.index, child.size.height, y);
        if (_cellGeometry[child.rowKey] != geometry) {
          _cellGeometry[child.rowKey] = geometry;
          events.post('cell:${child.rowKey}', {
            'index': child.index,
            'key': child.rowKey,
            'length': child.size.height,
            'offset': y,
          });
        }
      }
      y += child.size.height;
      child = childAfter(child);
    }
    size = constraints.constrain(Size(constraints.maxWidth, y));
    if (_contentLength != size.height) {
      _contentLength = size.height;
      events.post('content', {'length': size.height});
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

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
