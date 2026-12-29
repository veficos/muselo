import 'package:flutter/gestures.dart' show GestureBinding, PointerCancelEvent, PointerEvent, PointerMoveEvent, PointerUpEvent;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/widgets.dart';

import '../../utils/platform_features.dart' show isDesktopPlatform;

/// 一组可拖拽排序的项目（歌单网格、PC 侧边栏的列表行），由各 [DragReorderItem] 共享。
///
/// 拖动时按指针悬停到的项目实时给出预览顺序，被拖项目在原处留半透明占位；松手时若位置变了，
/// 以新顺序里的下标调用 [onReorder]，没变则什么也不做。
///
/// 被拖项目随预览顺序换位时，它的控件可能被重建甚至销毁（换到网格另一行、滚出屏幕），而 Draggable
/// 在控件销毁后不再回调 onDragEnd，所以松手与自动滚动都由这里挂的全局指针路由处理，不依赖控件存活。
class DragReorderGroup extends ChangeNotifier {
  DragReorderGroup({required this.onReorder});

  /// 把 [id] 移到第 [index] 位（下标以移动后的顺序计）。
  final void Function(String id, int index) onReorder;

  List<String> _ids = const [];
  List<String>? _preview;
  String? _dragging;
  int? _pointer;
  double _distance = 0;
  VoidCallback? _onTapInPlace;
  EdgeDraggingAutoScroller? _autoScroller;

  /// 正在拖动的项目 id，未拖动时为 null。
  String? get dragging => _dragging;

  /// 要显示的顺序：拖动中返回预览顺序，否则原样返回 [ids]。每次 build 都应调用，以同步最新列表。
  List<String> order(List<String> ids) {
    final preview = _preview;
    _ids = ids;
    if (preview == null) return ids;
    // 拖动中列表被外部改动（同步、删除）：去掉已不存在的，补上新加入的。
    final present = ids.toSet();
    preview.removeWhere((id) => !present.contains(id));
    for (final id in ids) {
      if (!preview.contains(id)) preview.add(id);
    }
    return preview;
  }

  void _start(String id, int pointer, ScrollableState? scrollable, VoidCallback? onTapInPlace) {
    _finish(commit: false);
    _dragging = id;
    _preview = [..._ids];
    _pointer = pointer;
    _distance = 0;
    _onTapInPlace = onTapInPlace;
    _autoScroller = scrollable == null ? null : EdgeDraggingAutoScroller(scrollable, velocityScalar: 40);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointer);
    notifyListeners();
  }

  void _handlePointer(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      _distance += event.delta.distance;
      _autoScroller?.startAutoScrollIfNecessary(Rect.fromCenter(center: event.position, width: 60, height: 60));
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      final tapInPlace = _onTapInPlace;
      final moved = _finish(commit: event is PointerUpEvent);
      // 长按后基本没动就松手：当作原本的长按（弹出菜单）。
      if (!moved && _distance < 8 && event is PointerUpEvent) tapInPlace?.call();
    }
  }

  void _hover(String target) {
    final dragging = _dragging, preview = _preview;
    if (dragging == null || preview == null || target == dragging) return;
    final from = preview.indexOf(dragging), to = preview.indexOf(target);
    if (from < 0 || to < 0) return;
    preview
      ..removeAt(from)
      ..insert(to, dragging);
    notifyListeners();
  }

  /// 结束拖动；[commit] 为 true 且位置变化时提交并返回 true。
  bool _finish({required bool commit}) {
    if (_pointer == null) return false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_handlePointer);
    _autoScroller?.stopAutoScroll();
    _autoScroller = null;
    _pointer = null;
    _onTapInPlace = null;
    final id = _dragging, preview = _preview;
    _dragging = null;
    _preview = null;
    notifyListeners();
    if (!commit || id == null || preview == null) return false;
    final index = preview.indexOf(id);
    if (index < 0 || index == _ids.indexOf(id)) return false;
    onReorder(id, index);
    return true;
  }

  @override
  void dispose() {
    _finish(commit: false);
    super.dispose();
  }
}

/// [DragReorderGroup] 中的一项：本身是放置目标，同时可被拖起。
///
/// 触屏上长按拖起（[LongPressDraggable]）：长按后没拖动就松手时调用 [onLongPress]（原本的长按菜单），
/// 拖动了才是排序。PC 上按住直接拖（[Draggable]），右键菜单由 [child] 自己处理。
/// 靠近所在滚动区域边缘时自动滚动。
class DragReorderItem extends StatefulWidget {
  const DragReorderItem({
    super.key,
    required this.group,
    required this.id,
    required this.child,
    required this.feedback,
    this.onLongPress,
    this.axis,
  });

  final DragReorderGroup group;
  final String id;
  final Widget child;

  /// 拖动时跟随指针的样子，通常是 [child] 的一份副本。
  final Widget feedback;

  /// 触屏：长按但没拖动就松手时调用。
  final VoidCallback? onLongPress;

  /// 只允许沿此方向拖动（列表为竖直方向）。
  final Axis? axis;

  @override
  State<DragReorderItem> createState() => _DragReorderItemState();
}

class _DragReorderItemState extends State<DragReorderItem> {
  /// 按下的指针 id。Draggable 的 onDragStarted 不带指针 id，只能在这里记下。
  int? _pointer;

  void _handleStarted() {
    final pointer = _pointer;
    if (pointer == null) return;
    widget.group._start(widget.id, pointer, Scrollable.maybeOf(context), widget.onLongPress);
    if (!isDesktopPlatform) HapticFeedback.mediumImpact();
  }

  @override
  Widget build(BuildContext context) {
    final dragging = widget.group.dragging == widget.id;
    final target = DragTarget<String>(
      onWillAcceptWithDetails: (details) {
        widget.group._hover(widget.id);
        return details.data != widget.id;
      },
      builder: (context, _, _) => AnimatedOpacity(
        opacity: dragging ? 0.3 : 1,
        duration: const Duration(milliseconds: 120),
        child: widget.child,
      ),
    );
    // 拖动中的副本显示在根 Overlay 里，取不到这里的文字样式与图标主题（文字会出现黄色双下划线），需一并带过去。
    final feedback = InheritedTheme.captureAll(
      context,
      // 整行（纵向）拖动不放大：行与屏幕同宽，放大后两端会超出屏幕。
      IgnorePointer(child: Transform.scale(scale: widget.axis == Axis.vertical ? 1 : 1.04, child: Opacity(opacity: 0.92, child: widget.feedback))),
    );
    final draggable = isDesktopPlatform
        ? Draggable<String>(data: widget.id, axis: widget.axis, feedback: feedback, onDragStarted: _handleStarted, child: target)
        : LongPressDraggable<String>(
            data: widget.id,
            axis: widget.axis,
            feedback: feedback,
            hapticFeedbackOnStart: false,
            onDragStarted: _handleStarted,
            child: target,
          );
    return Listener(onPointerDown: (e) => _pointer = e.pointer, child: draggable);
  }
}
