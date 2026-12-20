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
///
/// 面板内含 [IosSheetDetents] 时还支持 iOS 的中 / 大两档：中档向上拖展开到大档，
/// 大档向下拖收回中档，中档再向下拖才关闭。
class IosSheetDrag extends StatefulWidget {
  final Widget child;
  final VoidCallback? onDismiss;
  const IosSheetDrag({super.key, required this.child, this.onDismiss});

  /// 拖动区域。没有外层 [IosSheetDrag] 或不可拖动时原样返回。
  static Widget handle({required Widget child}) => _IosSheetDragHandle(child: child);

  /// sheet 顶部的 grabber：只有 sheet 真能拖动（可下拉关闭或有档位）时才画，
  /// 否则一根拖不动的拖动条只会误导用户（HIG）。读屏下可轻点它关闭 sheet。
  static Widget grabber() => const _IosSheetGrabber();

  @override
  State<IosSheetDrag> createState() => _IosSheetDragState();
}

enum _DragMode { dismiss, resize }

class _IosSheetDragState extends State<IosSheetDrag> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, lowerBound: 0, upperBound: double.infinity, value: 0);
  bool _closing = false;
  _IosSheetDetentsState? _detents;

  /// 本次拖动是在调档位还是在下拉关闭；由拖动的第一帧决定，整次手势不变。
  _DragMode? _mode;

  bool get dismissible => widget.onDismiss != null;
  bool get enabled => dismissible && !_closing;
  bool get draggable => dismissible || _detents != null;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double get _height => context.size?.height ?? 400;

  void _attachDetents(_IosSheetDetentsState? d) {
    if (_detents == d) return;
    _detents = d;
    // 档位在子树里注册：等这一帧建完再刷新 grabber / 拖动区域
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  void _start(DragStartDetails _) => _mode = null;

  void _update(DragUpdateDetails d) {
    if (_closing) return;
    final detents = _detents;
    _mode ??= detents != null && _c.value == 0 && (detents.expanded || d.delta.dy < 0) ? _DragMode.resize : _DragMode.dismiss;
    if (_mode == _DragMode.resize) {
      detents?._dragBy(-d.delta.dy);
      return;
    }
    if (!enabled) return;
    // 向上拖不超过原位（clamp 到 0）
    final next = _c.value + d.delta.dy;
    _c.value = next < 0 ? 0 : next;
  }

  void _end(DragEndDetails d) {
    final mode = _mode;
    _mode = null;
    final v = d.velocity.pixelsPerSecond.dy;
    if (mode == _DragMode.resize) {
      _detents?._settle(v);
      return;
    }
    if (!enabled) return;
    if (_c.value > _height * 0.3 || v > 900) {
      _dismiss(v);
    } else {
      _c.animateTo(0, duration: MuseloMotion.of(context, MuseloMotion.fast), curve: Curves.easeOutCubic);
    }
  }

  /// 滑出并关闭；[velocity] 为松手时向下的速度。
  void _dismiss([double velocity = 0]) {
    if (!enabled) return;
    _closing = true;
    final remaining = (_height - _c.value).clamp(0, _height);
    final ms = MuseloMotion.reduceMotion(context) ? 0 : (remaining / (velocity > 900 ? velocity : 1400) * 1000).clamp(80, 260).round();
    _c.animateTo(_height, duration: Duration(milliseconds: ms), curve: Curves.easeOut).whenComplete(() => widget.onDismiss?.call());
  }

  @override
  Widget build(BuildContext context) => _IosSheetDragScope(
        state: this,
        draggable: draggable,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) => Transform.translate(offset: Offset(0, _c.value), child: child),
          child: widget.child,
        ),
      );
}

class _IosSheetDragScope extends InheritedWidget {
  final _IosSheetDragState state;
  final bool draggable;
  const _IosSheetDragScope({required this.state, required this.draggable, required super.child});
  @override
  bool updateShouldNotify(_IosSheetDragScope oldWidget) => oldWidget.state != state || oldWidget.draggable != draggable;
}

class _IosSheetDragHandle extends StatelessWidget {
  final Widget child;
  const _IosSheetDragHandle({required this.child});

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_IosSheetDragScope>();
    if (scope == null || !scope.draggable) return child;
    final state = scope.state;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: state._start,
      onVerticalDragUpdate: state._update,
      onVerticalDragEnd: state._end,
      child: child,
    );
  }
}

class _IosSheetGrabber extends StatelessWidget {
  const _IosSheetGrabber();

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_IosSheetDragScope>();
    if (scope == null || !scope.draggable) return const SizedBox.shrink();
    final state = scope.state;
    if (!state.dismissible) return const ExcludeSemantics(child: IosGrabber());
    return Semantics(
      button: true,
      label: i18n.t('close'),
      excludeSemantics: true,
      onTap: () => state._dismiss(),
      child: const IosGrabber(),
    );
  }
}

/// sheet 的中 / 大两档（iOS medium / large detent），用于很长的列表 sheet。
///
/// 放在 [IosSheetDrag] 面板里、grabber 与标题栏下方的内容位置：打开时停在中档
/// （约半屏，[medium] 为屏幕高度比例），拖动 grabber / 标题栏向上展开到大档（用满
/// 父级给的最大高度），大档向下拖回中档；中档向下拖则交给 [IosSheetDrag] 关闭。
/// 内容自己负责滚动（中档时只是可视区域变矮）。
class IosSheetDetents extends StatefulWidget {
  final Widget child;
  final double medium;
  const IosSheetDetents({super.key, required this.child, this.medium = 0.5});

  @override
  State<IosSheetDetents> createState() => _IosSheetDetentsState();
}

class _IosSheetDetentsState extends State<IosSheetDetents> with SingleTickerProviderStateMixin {
  _IosSheetDragState? _drag;

  /// 0 = 中档，1 = 大档；拖动时跟手取中间值。
  late final AnimationController _t = AnimationController(vsync: this, value: 0);
  double _range = 1;

  bool get expanded => _t.value > 0.001;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final drag = context.dependOnInheritedWidgetOfExactType<_IosSheetDragScope>()?.state;
    if (drag == _drag) return;
    _drag?._attachDetents(null);
    _drag = drag;
    _drag?._attachDetents(this);
  }

  @override
  void dispose() {
    _drag?._attachDetents(null);
    _t.dispose();
    super.dispose();
  }

  /// 本次拖动开始时是否在大档：松手时据此判断是否换了档位（换档才给触感）。
  bool? _dragStartLarge;

  void _dragBy(double dy) {
    if (_range <= 0) return;
    _dragStartLarge ??= _t.value >= 0.5;
    _t.stop();
    _t.value = (_t.value + dy / _range).clamp(0.0, 1.0);
  }

  /// 松手吸附到最近的档位；快速上甩 / 下甩直接到对应档位。[velocity] 向下为正。
  void _settle(double velocity) {
    final startLarge = _dragStartLarge ?? _t.value >= 0.5;
    _dragStartLarge = null;
    final large = velocity < -700 ? true : velocity > 700 ? false : _t.value >= 0.5;
    // 档位吸附是有意义的状态变化：给一次选择触感（与系统 sheet 一致）
    if (large != startLarge) IosHaptics.selection();
    _t.animateTo(large ? 1.0 : 0.0, duration: MuseloMotion.of(context, MuseloMotion.control), curve: IosMotion.sheetCurve);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(builder: (context, c) {
      final large = c.maxHeight.isFinite ? c.maxHeight : screen * 0.78;
      final medium = (screen * widget.medium).clamp(0.0, large).toDouble();
      _range = large - medium;
      return AnimatedBuilder(
        animation: _t,
        builder: (context, child) => SizedBox(height: medium + _range * _t.value, child: child),
        child: widget.child,
      );
    });
  }
}
