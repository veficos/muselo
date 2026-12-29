import 'package:flutter/widgets.dart';

import '../../theme/tokens/tokens.dart';

/// 页面内推入的二级视图（收藏页的歌曲列表、设置的二级页）使用的 iOS 左边缘右滑返回。
///
/// [controller] 是二级视图的推入进度：1 = 完全显示，0 = 已退回上一级。手指按在左边缘 [edgeWidth] 内向右拖时
/// 直接跟手修改它；松手时越过一半或快速右甩就退回（先调 [onBack]，动画到 0 后再调 [onSettled]），否则弹回 1。
/// 拖动期间 [onDragStateChanged] 报 true，调用方应据此改用线性进度、不要再套曲线，转场才会跟手。
///
/// 需放在 Stack 里，自身是一个贴左（RTL 时贴右）的 Positioned。
class IosEdgeSwipeBack extends StatefulWidget {
  final AnimationController controller;
  final VoidCallback onBack;
  final VoidCallback? onSettled;
  final ValueChanged<bool>? onDragStateChanged;
  final bool enabled;
  const IosEdgeSwipeBack({
    super.key,
    required this.controller,
    required this.onBack,
    this.onSettled,
    this.onDragStateChanged,
    this.enabled = true,
  });

  /// 左边缘手势区宽度，与 iOS 系统的边缘返回区相近。
  static const double edgeWidth = 20;

  @override
  State<IosEdgeSwipeBack> createState() => _IosEdgeSwipeBackState();
}

class _IosEdgeSwipeBackState extends State<IosEdgeSwipeBack> {
  double _width = 1;
  bool _dragging = false;

  void _setDragging(bool v) {
    if (_dragging == v) return;
    _dragging = v;
    widget.onDragStateChanged?.call(v);
  }

  void _start(DragStartDetails d) {
    _width = context.findAncestorRenderObjectOfType<RenderBox>()?.size.width ?? MediaQuery.sizeOf(context).width;
    if (_width <= 0) _width = 1;
    widget.controller.stop();
    _setDragging(true);
  }

  // dx 为朝「返回」方向（LTR 向右）的位移，按视图宽度换算成进度。
  void _update(double dx) {
    if (!_dragging) return;
    final c = widget.controller;
    c.value = (c.value - dx / _width).clamp(0.0, 1.0);
  }

  // v 为朝「返回」方向的速度（逻辑像素 / 秒），±300 以上视为快速甩动。
  void _end(double v) {
    if (!_dragging) return;
    final c = widget.controller;
    final back = v > 300 || (v > -300 && c.value < 0.5);
    if (back) widget.onBack();
    // 退回必须用 animateBack：animateTo(0) 结束时状态是 completed 而不是 dismissed，调用方会误以为视图还开着。
    final settle = back
        ? c.animateBack(0, duration: MuseloMotion.fast, curve: Curves.easeOut)
        : c.animateTo(1, duration: MuseloMotion.fast, curve: Curves.easeOut);
    settle.whenCompleteOrCancel(() {
      if (!mounted) return;
      _setDragging(false);
      if (back) widget.onSettled?.call();
    });
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    if (!widget.enabled) return const PositionedDirectional(start: 0, top: 0, width: 0, height: 0, child: SizedBox.shrink());
    return PositionedDirectional(
      start: 0,
      top: 0,
      bottom: 0,
      width: IosEdgeSwipeBack.edgeWidth,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: _start,
        onHorizontalDragUpdate: (d) => _update(rtl ? -d.primaryDelta! : d.primaryDelta!),
        onHorizontalDragEnd: (d) => _end(rtl ? -(d.primaryVelocity ?? 0) : d.primaryVelocity ?? 0),
        onHorizontalDragCancel: () => _end(0),
      ),
    );
  }
}
