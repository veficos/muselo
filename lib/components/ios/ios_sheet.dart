import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../common/button.dart';
import '../common/text.dart';
import '../glass/glass.dart';
import 'ios_theme.dart';

/// iOS sheet 的标题栏：标题居中（headline），右侧圆形关闭按钮（xmark）。
/// 整个标题栏连同上方的 grabber 都是 [IosSheetDrag] 的拖动区域。
class IosSheetHeader extends StatelessWidget {
  final String title;

  /// 为 null 时不显示关闭按钮
  final VoidCallback? onClose;
  const IosSheetHeader({super.key, required this.title, this.onClose});

  static double get height => scaleSizeH(48);

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final button = scaleSizeW(30);
    final side = onClose == null ? MuseloSpace.lg : IosMetrics.touchTarget + MuseloSpace.xs;
    return SizedBox(
      height: title.isEmpty && onClose == null ? scaleSizeH(10) : height,
      child: Stack(children: [
        Positioned.fill(
          left: side,
          right: side,
          child: Center(
            child: Semantics(
              header: true,
              child: MuseloText(
                title,
                size: IosType.ptHeadline,
                fontWeight: IosType.semibold,
                color: MuseloGlass.foreground(theme),
                numberOfLines: 1,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
        if (onClose != null)
          Positioned(
            right: MuseloSpace.xs,
            top: 0,
            bottom: 0,
            width: IosMetrics.touchTarget,
            child: Semantics(
              button: true,
              label: i18n.t('close'),
              excludeSemantics: true,
              child: MuseloTouchableOpacity(
                activeOpacity: 0.5,
                onPress: () {
                  IosHaptics.light();
                  onClose!();
                },
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: theme.tokens.fill, shape: BoxShape.circle),
                    child: SizedBox.square(
                      dimension: button,
                      child: Icon(CupertinoIcons.xmark, size: scaleSizeW(13), weight: 700, color: MuseloGlass.foregroundMuted(theme)),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// 下拉关闭：包住整个 sheet 面板，[IosSheetDrag.handle] 包住 grabber 与标题栏作为拖动区域
/// （不拦截内容区的滚动）。拖过阈值或快速下滑时滑出并调用 [onDismiss]，否则回弹。
class IosSheetDrag extends StatefulWidget {
  final Widget child;
  final VoidCallback? onDismiss;
  const IosSheetDrag({super.key, required this.child, this.onDismiss});

  /// 拖动区域。没有外层 [IosSheetDrag] 或不可关闭时原样返回。
  static Widget handle({required Widget child}) => _IosSheetDragHandle(child: child);

  @override
  State<IosSheetDrag> createState() => _IosSheetDragState();
}

class _IosSheetDragState extends State<IosSheetDrag> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, lowerBound: 0, upperBound: double.infinity, value: 0);
  bool _closing = false;

  bool get enabled => widget.onDismiss != null && !_closing;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double get _height => context.size?.height ?? 400;

  void _update(DragUpdateDetails d) {
    if (!enabled) return;
    // 向上拖不超过原位（clamp 到 0）
    final next = _c.value + d.delta.dy;
    _c.value = next < 0 ? 0 : next;
  }

  void _end(DragEndDetails d) {
    if (!enabled) return;
    final v = d.velocity.pixelsPerSecond.dy;
    if (_c.value > _height * 0.3 || v > 900) {
      _closing = true;
      IosHaptics.light();
      final remaining = (_height - _c.value).clamp(0, _height);
      final ms = MuseloMotion.reduceMotion(context) ? 0 : (remaining / (v > 900 ? v : 1400) * 1000).clamp(80, 260).round();
      _c.animateTo(_height, duration: Duration(milliseconds: ms), curve: Curves.easeOut).whenComplete(() => widget.onDismiss?.call());
    } else {
      _c.animateTo(0, duration: MuseloMotion.of(context, MuseloMotion.fast), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) => _IosSheetDragScope(
        state: this,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) => Transform.translate(offset: Offset(0, _c.value), child: child),
          child: widget.child,
        ),
      );
}

class _IosSheetDragScope extends InheritedWidget {
  final _IosSheetDragState state;
  const _IosSheetDragScope({required this.state, required super.child});
  @override
  bool updateShouldNotify(_IosSheetDragScope oldWidget) => oldWidget.state != state;
}

class _IosSheetDragHandle extends StatelessWidget {
  final Widget child;
  const _IosSheetDragHandle({required this.child});

  @override
  Widget build(BuildContext context) {
    final state = context.dependOnInheritedWidgetOfExactType<_IosSheetDragScope>()?.state;
    if (state == null || state.widget.onDismiss == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragUpdate: state._update,
      onVerticalDragEnd: state._end,
      child: child,
    );
  }
}
