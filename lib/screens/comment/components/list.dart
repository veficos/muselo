import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../components/common/native_pull_refresh.dart';
import '../../../components/ios/ios_states.dart';
import '../../../components/common/list_end_reached.dart';
import 'comment_floor.dart';
import '../../../theme/tokens/tokens.dart';

/// 评论列表视图：下拉刷新、滚到底部加载更多，以及底部的加载/结束/错误/空状态。
///
/// 数据和状态由父组件通过 [CommentListState.setList]、[CommentListState.setStatus] 推入；
/// 状态取值为 idle、loading、refreshing、end、error，只有 idle 时才会触发加载更多。
class CommentList extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;

  /// 由外部持有（评论页根据它收起页头），本组件不负责释放。
  final ScrollController controller;

  /// 顶部留白高度：页头叠在列表上方，内容从页头下方开始。
  final double topPadding;

  /// 加载结束却一条评论都没有时显示的空状态标题（例如咪咕很多歌没有热门评论）。
  final String emptyText;
  const CommentList({
    super.key,
    required this.onRefresh,
    required this.onLoadMore,
    required this.controller,
    required this.emptyText,
    this.topPadding = 0,
  });
  @override
  State<CommentList> createState() => CommentListState();
}

/// [CommentList] 的状态，父组件通过 GlobalKey 调用其方法。
class CommentListState extends State<CommentList> {
  List<Map<String, dynamic>> _list = [];
  String _status = 'idle';
  ScrollController get _controller => widget.controller;
  late final ListEndReached _endReached;
  Completer<void>? _refreshCompletion;

  void setList(List<Map<String, dynamic>> list) {
    if (!mounted) return;
    setState(() => _list = list);
    _endReached.schedule();
  }

  List<Map<String, dynamic>> getList() => _list;

  /// 设置列表状态；切到 refreshing 以外的状态时结束下拉刷新动画。
  void setStatus(String val) {
    if (!mounted) return;
    setState(() => _status = val);
    if (val != 'refreshing') _finishRefresh();
    _endReached.schedule();
  }

  // 下拉刷新：刷新进行中时复用同一个 Future。onRefresh 返回后若状态仍是 refreshing，
  // 要等到 setStatus 切走才结束刷新动画。
  Future<void> _handleRefresh() {
    final existing = _refreshCompletion;
    if (existing != null) return existing.future;
    final completion = Completer<void>();
    _refreshCompletion = completion;
    Future<void>.sync(widget.onRefresh).then(
      (_) {
        if (identical(_refreshCompletion, completion) &&
            _status != 'refreshing') {
          _finishRefresh();
        }
      },
      onError: (Object error, StackTrace stack) {
        if (identical(_refreshCompletion, completion)) {
          _refreshCompletion = null;
        }
        if (!completion.isCompleted) completion.completeError(error, stack);
      },
    );
    return completion.future;
  }

  void _finishRefresh() {
    final completion = _refreshCompletion;
    _refreshCompletion = null;
    if (completion != null && !completion.isCompleted) completion.complete();
  }

  @override
  void initState() {
    super.initState();
    _endReached = ListEndReached(
      controller: _controller,
      canLoad: () => _status == 'idle',
      onLoadMore: () => widget.onLoadMore(),
    );
  }

  @override
  void dispose() {
    _finishRefresh();
    _endReached.dispose();
    super.dispose();
  }

  Widget _footer(BuildContext context) {
    // 首屏就加载失败、没有任何评论时，用整块的错误状态而不是一行小字；
    // 重试走刷新流程，以便同时取回总数和页数。
    if (_status == 'error' && _list.isEmpty) {
      return IosEmptyState.error(inline: true, onRetry: () => _handleRefresh().catchError((_) {}));
    }
    // 已到底却一条都没有时，给出明确的空状态而不是一行「没有更多」，免得看起来像没加载出来。
    if (_status == 'end' && _list.isEmpty) {
      return IosEmptyState(icon: CupertinoIcons.chat_bubble_2, title: widget.emptyText, inline: true);
    }
    return IosListFooter(
      loading: _status == 'loading' || (_status == 'refreshing' && _list.isEmpty),
      end: _status == 'end',
      error: _status == 'error',
      onRetry: widget.onLoadMore,
    );
  }

  @override
  Widget build(BuildContext context) {
    return NativePullRefresh(
      edgeOffset: widget.topPadding,
      onRefresh: _handleRefresh,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _endReached.onMetrics,
        child: CustomScrollView(
          controller: _controller,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: SizedBox(height: widget.topPadding)),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: MuseloSpace.gutter),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, i) => CommentFloor(
                    key: ValueKey(_list[i]['id']),
                    comment: _list[i],
                  ),
                  childCount: _list.length,
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: MuseloSpace.gutter),
                child: _footer(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
