import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;

// 按钮分工（遵循 iOS HIG）：
//   - prominent（主色实底，页面主操作）：IosProminentButton
//   - bordered / glass（次要操作，可带主色着色）：GlassPillButton
//   - plain（导航栏纯文字按钮）：IosBarTextButton
//   - icon：GlassIconButton（浮动玻璃圆钮）、IosBarIconButton（导航栏图标）
// MuseloButton 不是独立按钮，而是整行 / 整格的按压高亮容器（列表行、搜索建议等），外观由调用方决定；
// 需要独立的次要按钮时用 GlassPillButton。

/// 按钮最小点按尺寸：移动端取 HIG 的 44pt，桌面端鼠标指向精确，28pt 即可。
double get minButtonHitExtent => isDesktopPlatform ? 28 : MuseloSize.touchTarget;

/// 透明点按区：视觉不变，只把可点范围撑到 [minButtonHitExtent] 并让视觉居中。
/// [expand] 为 true 时横向撑满，否则宽度随内容。
///
/// 必须放在 `HitTestBehavior.opaque` 的手势检测器之内，撑出来的空白区域才算点中。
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

/// 整行 / 整格的按压高亮容器：按下时在背景之上叠一层主题高亮色（iOS 风格，不用 Material 水波纹）。
/// [disabled] 时半透明且不响应手势。
class MuseloButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPress;
  final VoidCallback? onLongPress;
  final bool disabled;

  /// 以下为布局与外观属性，单位是逻辑像素（调用方已用 scaleSizeW/H 缩放过）。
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
    btn = _touchableSemantics(btn, enabled: !widget.disabled);
    if (widget.margin != null) {
      btn = Padding(padding: widget.margin!, child: btn);
    }
    return btn;
  }
}

class MuseloTouchableOpacity extends StatefulWidget {
  /// 仿 React Native TouchableOpacity：按下时把子组件不透明度降到 [activeOpacity]，松手 150ms 渐回。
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
      return _touchableSemantics(child, enabled: false);
    }
    return _touchableSemantics(
      GestureDetector(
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
    );
  }
}

class MuseloTouchableHighlight extends StatefulWidget {
  /// 仿 React Native TouchableHighlight：按下时显示 [underlayColor] 背景。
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
