import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import 'view_measurement.dart';

// 按钮分工（iOS HIG）：
//   - prominent（主色实底，页面主操作）：IosProminentButton
//   - bordered / glass（次要操作，可带主色着色）：GlassPillButton
//   - plain（导航栏纯文字按钮）：IosBarTextButton
//   - icon：GlassIconButton（浮动玻璃圆钮）、IosBarIconButton（导航栏图标）
// MuseloButton 不是独立按钮，而是整行 / 整格的按压高亮容器（列表行、搜索建议等），
// 外观由调用方决定；需要一个独立的次要按钮时用 GlassPillButton。

/// 按钮最小点按尺寸：移动端 44pt（HIG），桌面端鼠标精确，28pt 即可。
double get minButtonHitExtent => isDesktopPlatform ? 28 : MuseloSize.touchTarget;

/// 把小于最小点按尺寸的按钮视觉放进一个透明的点按区：视觉不变，只把可点范围撑到
/// [minButtonHitExtent]，并居中视觉。[expand] 为 true 时横向撑满，否则按内容宽度。
/// 需放在手势检测（HitTestBehavior.opaque）之内，撑出来的空白才算点中。
class ButtonHitBox extends StatelessWidget {
  final Widget child;
  final bool expand;
  const ButtonHitBox({super.key, required this.child, this.expand = false});

  @override
  Widget build(BuildContext context) {
    final min = minButtonHitExtent;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: min, minWidth: min),
      child: Align(widthFactor: expand ? null : 1, heightFactor: 1, child: child),
    );
  }
}

Widget _touchableSemantics(Widget child, {bool enabled = true}) =>
    MergeSemantics(
      child: Semantics(button: true, enabled: enabled, child: child),
    );

class MuseloButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPress;
  final VoidCallback? onLongPress;
  final bool disabled;

  /// 以下为布局与外观属性（逻辑像素，调用方已用 scaleSizeW/H 缩放）
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final Color? color;
  final BorderRadius? borderRadius;
  final AlignmentGeometry? alignment;
  final BoxConstraints? constraints;

  const MuseloButton({
    super.key,
    required this.child,
    this.onPress,
    this.onLongPress,
    this.disabled = false,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.color,
    this.borderRadius,
    this.alignment,
    this.constraints,
  });

  @override
  State<MuseloButton> createState() => MuseloButtonState();
}

class MuseloButtonState extends State<MuseloButton> {
  bool _pressed = false;
  void _set(bool v) {
    if (_pressed != v && mounted) setState(() => _pressed = v);
  }

  /// 按钮的原生测量节点（保持与原组件相同的视图层级）
  final _measurement = ViewMeasurementHandle();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final radius = widget.borderRadius ?? BorderRadius.zero;
    Widget content = widget.child;
    if (widget.padding != null) {
      content = Padding(padding: widget.padding!, child: content);
    }
    if (widget.alignment != null) {
      content = Align(
        alignment: widget.alignment!,
        widthFactor: widget.width == null ? 1 : null,
        heightFactor: widget.height == null ? 1 : null,
        child: content,
      );
    }
    // iOS 的按压反馈：整块背景加一层高亮，不用 Material 水波纹
    Widget btn = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.disabled ? null : (_) => _set(true),
      onTapUp: widget.disabled ? null : (_) => _set(false),
      onTapCancel: widget.disabled ? null : () => _set(false),
      onTap: widget.disabled ? null : widget.onPress ?? () {},
      onLongPress: widget.disabled || widget.onLongPress == null
          ? null
          : () {
              _set(false);
              widget.onLongPress!();
            },
      child: DecoratedBox(
        decoration: BoxDecoration(color: widget.color, borderRadius: radius),
        position: DecorationPosition.background,
        child: DecoratedBox(
          decoration: BoxDecoration(color: _pressed ? theme.tokens.highlight : null, borderRadius: radius),
          position: DecorationPosition.foreground,
          child: content,
        ),
      ),
    );
    if (widget.width != null ||
        widget.height != null ||
        widget.constraints != null) {
      btn = Container(
        width: widget.width,
        height: widget.height,
        constraints: widget.constraints,
        child: btn,
      );
    }
    btn = Opacity(opacity: widget.disabled ? 0.3 : 1, child: btn);
    btn = ViewMeasurementTarget(handle: _measurement, child: btn);
    btn = _touchableSemantics(btn, enabled: !widget.disabled);
    if (widget.margin != null) {
      btn = Padding(padding: widget.margin!, child: btn);
    }
    return btn;
  }
}

/// 对应 TouchableOpacity：按下时降低不透明度
class MuseloTouchableOpacity extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPress;
  final VoidCallback? onLongPress;
  final double activeOpacity;
  final bool disabled;
  final EdgeInsetsGeometry? padding;
  final HitTestBehavior behavior;
  const MuseloTouchableOpacity({
    super.key,
    required this.child,
    this.onPress,
    this.onLongPress,
    this.activeOpacity = 0.2,
    this.disabled = false,
    this.padding,
    this.behavior = HitTestBehavior.opaque,
  });
  @override
  State<MuseloTouchableOpacity> createState() => MuseloTouchableOpacityState();
}

class MuseloTouchableOpacityState extends State<MuseloTouchableOpacity> {
  bool _pressed = false;
  final _measurement = ViewMeasurementHandle();
  void measure(MeasurementCallback callback) => _measurement.measure(callback);

  void _set(bool v) {
    if (_pressed != v && mounted) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    Widget child = widget.child;
    if (widget.padding != null) {
      child = Padding(padding: widget.padding!, child: child);
    }
    if (widget.disabled) {
      return _touchableSemantics(
        ViewMeasurementTarget(handle: _measurement, child: child),
        enabled: false,
      );
    }
    return _touchableSemantics(
      ViewMeasurementTarget(
        handle: _measurement,
        child: GestureDetector(
          behavior: widget.behavior,
          onTapDown: (_) => _set(true),
          onTapUp: (_) => _set(false),
          onTapCancel: () => _set(false),
          onTap: widget.onPress,
          onLongPress: widget.onLongPress == null
              ? null
              : () {
                  _set(false);
                  widget.onLongPress!();
                },
          child: AnimatedOpacity(
            opacity: _pressed ? widget.activeOpacity : 1,
            duration: Duration(milliseconds: _pressed ? 0 : 150),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// 对应 TouchableHighlight：按下时显示 underlayColor 背景
class MuseloTouchableHighlight extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPress;
  final Color underlayColor;
  final BorderRadius? borderRadius;
  const MuseloTouchableHighlight({
    super.key,
    required this.child,
    this.onPress,
    required this.underlayColor,
    this.borderRadius,
  });
  @override
  State<MuseloTouchableHighlight> createState() => _MuseloTouchableHighlightState();
}

class _MuseloTouchableHighlightState extends State<MuseloTouchableHighlight> {
  bool _pressed = false;
  void _set(bool v) {
    if (_pressed != v && mounted) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) => _touchableSemantics(
    GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onPress,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _pressed ? widget.underlayColor : null,
          borderRadius: widget.borderRadius,
        ),
        child: widget.child,
      ),
    ),
  );
}
