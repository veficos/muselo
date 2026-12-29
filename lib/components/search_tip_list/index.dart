import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../theme/theme.dart';
import 'list.dart';
import '../../utils/frame.dart';
import '../glass/glass.dart';
import '../../theme/tokens/tokens.dart';

/// 搜索框下方的联想 / 历史提示浮层：列表从空变为非空时从上方纵向展开，变为空时收起。
///
/// 父组件需先通过 [SearchTipListState.setHeight] 告知可用高度（为 0 时不展开），再用 [SearchTipListState.setList] 推送数据。
/// 列表最多占可用高度的 80%，其余区域点按时回调 [onPressBg]（通常用于收起提示）。
class SearchTipList<T> extends StatefulWidget {
  final Widget Function(BuildContext context, T item, int index) renderItem;
  final double? itemExtent;
  final VoidCallback? onPressBg;
  const SearchTipList({
    super.key,
    required this.renderItem,
    this.itemExtent,
    this.onPressBg,
  });
  @override
  State<SearchTipList<T>> createState() => SearchTipListState<T>();
}

class SearchTipListState<T> extends State<SearchTipList<T>>
    with SingleTickerProviderStateMixin {
  // 动画由 Ticker 逐帧驱动而不是 AnimationController，以复现旧版按帧表插值的效果。
  late final Ticker _ticker;
  Duration? _firstFrame;
  bool? _showing;
  final _listKey = GlobalKey<SearchTipListViewState<T>>();
  bool _visible = false;
  bool _animatePlayed = true;
  List<T> _prevList = [];
  double _height = 0;
  double _translate = 0, _scale = 0;
  double _translateFrom = 0, _translateTo = 0;
  double _scaleFrom = 0, _scaleTo = 0;

  /// 展开 / 收起动画的缓动帧表：按 60fps 逐帧取值，共 19 帧（约 300ms），首尾对称的 ease-in-out。
  static const _frames = [
    0.0,
    0.010399641495410127,
    0.03774990450363654,
    0.07808196049642172,
    0.12888966719451447,
    0.18850926549555347,
    0.2558254986449122,
    0.3301445504411165,
    0.41122249920856196,
    0.5,
    0.588777500791438,
    0.6698554495588835,
    0.7441745013550877,
    0.8114907345044465,
    0.8711103328054856,
    0.9219180395035783,
    0.9622500954963634,
    0.9896003585045898,
    1.0,
  ];

  /// 结束当前动画；若是收起动画则同时隐藏浮层。
  void _completeAnimation() {
    final showing = _showing;
    if (showing == null) return;
    _showing = null;
    _ticker.stop();
    if (!showing) _visible = false;
    _animatePlayed = true;
  }

  void _commitView() {
    if (!_visible && _animatePlayed) _completeAnimation();
  }

  void _startAnimation({required bool showing}) {
    _completeAnimation();
    if (showing) {
      _translate = -_height / 2;
      _scale = 0;
    }
    _translateTo = showing ? 0 : -_height / 2;
    _scaleTo = showing ? 1 : 0;
    _showing = showing;
    _firstFrame = null;
    _ticker.start();
    setState(() {});
  }

  void _tick(Duration elapsed) {
    _commitView();
    if (_showing == null) {
      setState(() {});
      return;
    }
    if (_firstFrame == null) {
      _firstFrame = elapsed;
      _translateFrom = _translate;
      _scaleFrom = _scale;
    }
    // 按经过时间折算成 60fps 下的帧号，掉帧时直接跳到对应帧。
    final index = ((elapsed - _firstFrame!).inMilliseconds / (1000 / 60))
        .round();
    if (index >= _frames.length - 1) {
      _translate = _translateTo;
      _scale = _scaleTo;
      _completeAnimation();
    } else {
      _translate =
          _translateFrom + _frames[index] * (_translateTo - _translateFrom);
      _scale = _scaleFrom + _frames[index] * (_scaleTo - _scaleFrom);
    }
    setState(() {});
  }

  /// 推送新的提示列表：由空变非空时展开，由非空变空时收起。列表数据在宿主提交后的下一帧再交给内部视图。
  void setList(List<T> list) {
    if (_prevList.isNotEmpty) {
      if (list.isEmpty) _handleHide();
    } else if (list.isNotEmpty) {
      _handleShow();
    }
    _prevList = list;
    requestAnimationFrameWhenMounted(
      _listKey,
      () => _listKey.currentState?.setList(list),
      afterHostCommit: true,
    );
  }

  /// 设置浮层可用高度，用于计算展开动画的起始位移。
  void setHeight(double height) => _height = height;

  void _handleShow() {
    if (_height == 0) return;
    setState(() {
      _visible = true;
      _animatePlayed = false;
    });
    requestAnimationFrame(() {
      if (mounted) _startAnimation(showing: true);
    }, afterHostCommit: true);
  }

  void _handleHide() {
    setState(() => _animatePlayed = false);
    _startAnimation(showing: false);
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _commitView();
    if (!_visible && _animatePlayed) return const SizedBox.shrink();
    final theme = context.theme;
    return Positioned.fill(
      child: Transform.translate(
        offset: Offset(0, _translate),
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(1, _scale, 1),
          child: LayoutBuilder(
            builder: (context, c) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    constraints: BoxConstraints(maxHeight: c.maxHeight * 0.8),
                    decoration: BoxDecoration(
                      color: theme.tokens.background,
                      boxShadow: MuseloGlass.cardShadows(theme),
                    ),
                    child: SearchTipListView<T>(
                      key: _listKey,
                      renderItem: widget.renderItem,
                      itemExtent: widget.itemExtent,
                    ),
                  ),
                  Expanded(
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (_) => widget.onPressBg?.call(),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
