import 'package:flutter/widgets.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../common/text.dart';
import 'ios_theme.dart';

/// 行尾滑动露出的单个操作。
class IosSwipeAction {
  final String label;
  final VoidCallback onPress;

  /// 破坏性操作（移除、删除）用红底白字；否则用主色底。默认 true。
  final bool destructive;
  const IosSwipeAction({required this.label, required this.onPress, this.destructive = true});
}

/// 当前处于打开状态的行；同一时刻只允许一行打开，与 iOS 列表一致。
final ValueNotifier<Object?> _openRow = ValueNotifier<Object?>(null);

/// iOS 列表行的尾部滑动操作（swipe actions）。
///
/// 向阅读方向的反方向滑动露出操作按钮，松手时按距离与速度吸附到打开 / 关闭；滑过行宽 60% 即进入 full swipe，
/// 越过该阈值时给一次触感，松手直接执行操作。行打开时轻点行内任意处收起。
/// VoiceOver 下以 custom action 暴露同一操作，不依赖手势。
/// [enabled] 为 false 时完全不注册手势，避免与外层横向分页争抢。
class IosSwipeActions extends StatefulWidget {
  final Widget child;
  final IosSwipeAction action;
  final bool enabled;
  const IosSwipeActions({super.key, required this.child, required this.action, this.enabled = true});

  @override
  State<IosSwipeActions> createState() => _IosSwipeActionsState();
}

class _IosSwipeActionsState extends State<IosSwipeActions> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 0);
  double _width = 0;
  bool _armed = false;

  double get _actionWidth => scaleSizeW(88);

  /// 当前露出的宽度（逻辑像素，≥0）。
  double get _reveal => _c.value;

  @override
  void initState() {
    super.initState();
    _openRow.addListener(_onOtherOpened);
  }

  @override
  void dispose() {
    _openRow.removeListener(_onOtherOpened);
    if (_openRow.value == this) _openRow.value = null;
    _c.dispose();
    super.dispose();
  }

  void _onOtherOpened() {
    if (_openRow.value != this && _reveal > 0) _animateTo(0);
  }

  void _animateTo(double target) {
    _c.animateTo(target, duration: MuseloMotion.of(context, MuseloMotion.control), curve: MuseloMotion.standardCurve);
  }

  /// 打开方向的符号：LTR 下向左拖为打开（1），RTL 下向右拖为打开（-1）。
  double get _dir => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  void _onUpdate(DragUpdateDetails d) {
    final next = (_reveal - d.delta.dx * _dir).clamp(0.0, _width);
    _c.value = next;
    final armed = _width > 0 && next > _width * 0.6;
    if (armed != _armed) {
      _armed = armed;
      IosHaptics.medium();
    }
  }

  void _onEnd(DragEndDetails d) {
    final v = -d.velocity.pixelsPerSecond.dx * _dir;
    if (_armed) {
      _armed = false;
      _perform(full: true);
      return;
    }
    // 速度阈值 300px/s：快速甩动直接决定开合，否则按是否露出过半判断。
    final open = v > 300 || (v > -300 && _reveal > _actionWidth / 2);
    if (open) {
      _openRow.value = this;
      _animateTo(_actionWidth);
    } else {
      _close();
    }
  }

  void _close() {
    if (_openRow.value == this) _openRow.value = null;
    _animateTo(0);
  }

  /// 执行操作；[full] 为 true 时先让按钮铺满整行再执行。执行后收起。
  Future<void> _perform({bool full = false}) async {
    if (full) {
      await _c.animateTo(_width, duration: MuseloMotion.of(context, MuseloMotion.fast), curve: MuseloMotion.standardCurve);
    }
    if (!mounted) return;
    widget.action.onPress();
    if (mounted) _close();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final theme = context.theme;
    final rtl = _dir < 0;
    final bg = widget.action.destructive ? theme.tokens.destructive : theme.tokens.accentSolid;
    final fg = widget.action.destructive ? const Color(0xFFFFFFFF) : theme.tokens.onAccent;
    return Semantics(
      customSemanticsActions: {CustomSemanticsAction(label: widget.action.label): () => widget.action.onPress()},
      child: LayoutBuilder(builder: (context, c) {
        _width = c.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragUpdate: _onUpdate,
          onHorizontalDragEnd: _onEnd,
          onHorizontalDragCancel: () {
            _armed = false;
            _close();
          },
          child: AnimatedBuilder(
            animation: _c,
            child: widget.child,
            builder: (context, child) {
              final reveal = _reveal;
              return ClipRect(
                child: Stack(children: [
                  if (reveal > 0)
                    Positioned(
                      top: 0,
                      bottom: 0,
                      left: rtl ? 0 : null,
                      right: rtl ? null : 0,
                      width: reveal,
                      child: GestureDetector(
                        onTap: () => _perform(),
                        child: ExcludeSemantics(
                          child: ColoredBox(
                            color: bg,
                            child: Align(
                              // full swipe 时文字贴住行首一侧跟着行走；否则在按钮里居中。
                              alignment: _armed
                                  ? (rtl ? Alignment.centerRight : Alignment.centerLeft)
                                  : Alignment.center,
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md),
                                child: MuseloText(widget.action.label, size: IosType.ptSubhead, fontWeight: IosType.semibold, color: fg, numberOfLines: 1),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Transform.translate(
                    offset: Offset(-reveal * _dir, 0),
                    child: reveal > 0
                        // 打开时轻点行内只负责收起，不触发行本身的点按。
                        ? GestureDetector(behavior: HitTestBehavior.opaque, onTap: _close, child: AbsorbPointer(child: child))
                        : child,
                  ),
                ]),
              );
            },
          ),
        );
      }),
    );
  }
}
