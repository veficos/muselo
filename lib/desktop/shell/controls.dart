import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../components/common/text.dart';
import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart' show setDesktopSpText;

/// 是否为 macOS：快捷键显示 ⌘ 等符号，主修饰键为 Command。
bool get isMacDesktop => defaultTargetPlatform == TargetPlatform.macOS;

/// 快捷键的显示文字：macOS 按系统菜单写法用 ⌃⌥⇧⌘ 符号，Windows / Linux 写成「Ctrl+Shift+K」。
/// [primary] 为 true 时包含主修饰键（macOS 的 ⌘，其他平台的 Ctrl）。
String shortcutLabel(String key, {bool primary = true, bool shift = false, bool alt = false, bool control = false}) {
  if (isMacDesktop) {
    return '${control ? '⌃' : ''}${alt ? '⌥' : ''}${shift ? '⇧' : ''}${primary ? '⌘' : ''}$key';
  }
  return [
    if (primary || control) 'Ctrl',
    if (alt) 'Alt',
    if (shift) 'Shift',
    key,
  ].join('+');
}

/// 主修饰键当前是否按下（macOS 为 Command，其他平台为 Ctrl）。
bool get primaryModifierPressed =>
    isMacDesktop ? HardwareKeyboard.instance.isMetaPressed : HardwareKeyboard.instance.isControlPressed;

/// 桌面专用文字：[size] 直接是桌面 pt（macOS 正文 13、次要 12、小字 11、最小 10；中文正文可用 14）。
///
/// [MuseloText] 的 size 会再走一遍手机 → 桌面的换算曲线并向下取整（14 → 12、12 → 11），桌面组件的字号会被缩小两次。
/// 这里用 [setDesktopSpText] 覆盖字号，只叠加用户字号设置与主题文字缩放；字体、阴影等其余行为不变。
class DesktopText extends StatelessWidget {
  final String text;
  final double size;
  final Color? color;
  final FontWeight? fontWeight;
  final int? numberOfLines;
  final TextAlign? textAlign;
  final TextStyle? style;
  const DesktopText(this.text, {super.key, required this.size, this.color, this.fontWeight, this.numberOfLines, this.textAlign, this.style});

  @override
  Widget build(BuildContext context) => MuseloText(
        text,
        size: size,
        color: color,
        fontWeight: fontWeight,
        numberOfLines: numberOfLines,
        textAlign: textAlign,
        style: TextStyle(fontSize: setDesktopSpText(size)).merge(style),
      );
}

/// 指针悬停提示，图标按钮靠它说明用途和快捷键；悬停半秒后出现，与系统工具栏一致。
class DesktopTooltip extends StatelessWidget {
  final String message;
  final String? shortcut;
  final Widget child;
  const DesktopTooltip({super.key, required this.message, this.shortcut, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Tooltip(
      message: shortcut == null ? message : '$message  $shortcut',
      waitDuration: const Duration(milliseconds: 500),
      excludeFromSemantics: true,
      preferBelow: true,
      verticalOffset: 22,
      textStyle: TextStyle(fontSize: setDesktopSpText(12), color: theme.tokens.label, height: 1.3),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: theme.tokens.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: theme.tokens.separator, width: 0.5),
        boxShadow: [BoxShadow(color: theme.tokens.shadow, blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: child,
    );
  }
}

/// 键盘焦点环：只在用键盘移动焦点时显示（鼠标点按不显示），颜色跟随强调色。
class DesktopFocusRing extends StatelessWidget {
  final bool visible;
  final BorderRadius radius;
  final Widget child;
  const DesktopFocusRing({super.key, required this.visible, required this.radius, required this.child});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: visible ? Border.all(color: context.theme.tokens.accent, width: 2) : null,
        ),
        child: child,
      );
}

/// 桌面图标按钮：悬停浅底、按下加深、禁用半透明；可 Tab 聚焦，空格或回车触发。
/// 悬停显示 [label] 与快捷键提示，屏幕阅读器读出 [label]。[onTap] 为 null 时禁用。
class DesktopIconButton extends StatefulWidget {
  final String label;
  final String? shortcut;
  final VoidCallback? onTap;

  /// 右键（或长按）触发的次要操作，如桌面歌词按钮的「锁定 / 解锁」。
  final VoidCallback? onSecondaryTap;
  final Widget child;
  final double size;
  final double? width;

  /// 实心按钮（播放 / 暂停）的底色；为 null 时是透明底的工具栏按钮。
  final Color? background;

  /// 处于开启状态（如侧边栏已收起、歌词已打开）时显示强调色淡底。
  final bool active;
  final bool circle;
  const DesktopIconButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.shortcut,
    this.onSecondaryTap,
    this.size = 30,
    this.width,
    this.background,
    this.active = false,
    this.circle = false,
  });

  @override
  State<DesktopIconButton> createState() => _DesktopIconButtonState();
}

class _DesktopIconButtonState extends State<DesktopIconButton> {
  bool _hover = false;
  bool _pressed = false;
  bool _focus = false;

  bool get _enabled => widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final bg = widget.background;
    Color fill;
    if (bg != null) {
      fill = !_enabled
          ? bg
          : _pressed
              ? Color.lerp(bg, const Color(0xFF000000), 0.12)!
              : _hover
                  ? Color.lerp(bg, const Color(0xFFFFFFFF), 0.12)!
                  : bg;
    } else if (_pressed && _enabled) {
      fill = theme.tokens.pressHighlight;
    } else if (widget.active) {
      fill = theme.tokens.glassSelection;
    } else if (_hover && _enabled) {
      fill = theme.tokens.highlight;
    } else {
      fill = const Color(0x00000000);
    }
    final radius = BorderRadius.circular(widget.circle ? widget.size : 7);
    final button = Semantics(
      button: true,
      enabled: _enabled,
      toggled: widget.active ? true : null,
      label: widget.label,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: _enabled,
        mouseCursor: MouseCursor.defer, // 按钮用箭头指针，手形只用于链接（HIG › Pointers）。
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            widget.onTap?.call();
            return null;
          }),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          onSecondaryTap: _enabled ? widget.onSecondaryTap : null,
          onLongPress: _enabled ? widget.onSecondaryTap : null,
          child: Opacity(
            opacity: _enabled ? 1 : 0.38,
            child: DesktopFocusRing(
              visible: _focus,
              radius: radius,
              // 实心按钮（播放 / 暂停）：带一圈同色柔光，按下时略微缩小；系统要求减弱动态效果时不缩放。
              child: AnimatedScale(
                scale: bg != null && _pressed && _enabled && !MediaQuery.disableAnimationsOf(context) ? 0.94 : 1,
                duration: const Duration(milliseconds: 110),
                curve: Curves.easeOut,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  width: widget.width ?? widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: radius,
                    boxShadow: bg != null && _enabled
                        ? [BoxShadow(color: bg.withValues(alpha: _hover ? 0.42 : 0.28), blurRadius: _hover ? 16 : 10, offset: const Offset(0, 3))]
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return DesktopTooltip(message: widget.label, shortcut: widget.shortcut, child: button);
  }
}

/// 指针操作的细滑条：悬停时加粗并显示圆钮，点按直接跳到该位置；拖动中连续回调 [onChanged]，结束时回调 [onChangeEnd]。
/// Tab 聚焦后可用方向键按 [keyStep] 调整；[wheel] 为 true 时滚轮也可调整（用于音量）。值域 0..1。
class DesktopSlider extends StatefulWidget {
  final double value;
  final bool enabled;
  final String semanticLabel;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;
  final double keyStep;
  final bool wheel;
  final double height;
  const DesktopSlider({
    super.key,
    required this.value,
    required this.onChanged,
    required this.onChangeEnd,
    required this.semanticLabel,
    this.enabled = true,
    this.keyStep = 0.05,
    this.wheel = false,
    this.height = 18,
  });
  @override
  State<DesktopSlider> createState() => _DesktopSliderState();
}

class _DesktopSliderState extends State<DesktopSlider> {
  bool _hover = false;
  bool _dragging = false;
  bool _focus = false;
  double _width = 1;
  double? _dragValue;

  double _at(Offset local) => (local.dx / _width).clamp(0.0, 1.0);

  void _step(double delta) {
    final v = (widget.value + delta).clamp(0.0, 1.0);
    widget.onChanged(v);
    widget.onChangeEnd(v);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final active = widget.enabled && (_hover || _dragging || _focus);
    final v = widget.value.clamp(0.0, 1.0);
    return Semantics(
      slider: true,
      label: widget.semanticLabel,
      value: '${(v * 100).round()}%',
      // 提供 onIncrease/onDecrease 时必须同时给出调整后的读数，否则 debug 构建每帧都会在语义断言处中断，
      // drawFrame 走不到 finalizeTree，切走的页面永远不会被销毁（曾导致「我的列表」打开请求被旧实例抢走）。
      increasedValue: widget.enabled ? '${((v + widget.keyStep).clamp(0.0, 1.0) * 100).round()}%' : null,
      decreasedValue: widget.enabled ? '${((v - widget.keyStep).clamp(0.0, 1.0) * 100).round()}%' : null,
      enabled: widget.enabled,
      onIncrease: widget.enabled ? () => _step(widget.keyStep) : null,
      onDecrease: widget.enabled ? () => _step(-widget.keyStep) : null,
      child: FocusableActionDetector(
        enabled: widget.enabled,
        mouseCursor: MouseCursor.defer,
        onShowHoverHighlight: (h) => setState(() => _hover = h),
        onShowFocusHighlight: (f) => setState(() => _focus = f),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowLeft): _StepIntent(-1),
          SingleActivator(LogicalKeyboardKey.arrowRight): _StepIntent(1),
          SingleActivator(LogicalKeyboardKey.arrowDown): _StepIntent(-1),
          SingleActivator(LogicalKeyboardKey.arrowUp): _StepIntent(1),
        },
        actions: {
          _StepIntent: CallbackAction<_StepIntent>(onInvoke: (i) {
            _step(i.direction * widget.keyStep);
            return null;
          }),
        },
        child: Listener(
          onPointerSignal: widget.enabled && widget.wheel
              ? (e) {
                  if (e is PointerScrollEvent) _step(e.scrollDelta.dy > 0 ? -widget.keyStep : widget.keyStep);
                }
              : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: widget.enabled ? (d) => widget.onChangeEnd(_at(d.localPosition)) : null,
            onHorizontalDragStart: widget.enabled
                ? (d) {
                    setState(() => _dragging = true);
                    _dragValue = _at(d.localPosition);
                    widget.onChanged(_dragValue!);
                  }
                : null,
            onHorizontalDragUpdate: widget.enabled
                ? (d) {
                    _dragValue = _at(d.localPosition);
                    widget.onChanged(_dragValue!);
                  }
                : null,
            onHorizontalDragEnd: widget.enabled
                ? (_) {
                    setState(() => _dragging = false);
                    widget.onChangeEnd(_dragValue ?? widget.value);
                    _dragValue = null;
                  }
                : null,
            child: SizedBox(
              height: widget.height,
              child: LayoutBuilder(builder: (context, c) {
                _width = c.maxWidth <= 0 ? 1 : c.maxWidth;
                final track = active ? 5.0 : 3.0;
                const knob = 12.0;
                return Stack(alignment: Alignment.centerLeft, clipBehavior: Clip.none, children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    height: track,
                    decoration: BoxDecoration(color: theme.tokens.controlTrack, borderRadius: BorderRadius.circular(track)),
                  ),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    height: track,
                    width: _width * v,
                    decoration: BoxDecoration(
                      color: widget.enabled ? theme.tokens.accent : theme.tokens.labelDisabled,
                      borderRadius: BorderRadius.circular(track),
                    ),
                  ),
                  if (active)
                    Positioned(
                      left: _width * v - knob / 2,
                      child: Container(
                        width: knob,
                        height: knob,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFFFF),
                          shape: BoxShape.circle,
                          border: _focus ? Border.all(color: theme.tokens.accent, width: 2) : null,
                          boxShadow: [BoxShadow(color: theme.tokens.shadow, blurRadius: 4, offset: const Offset(0, 1))],
                        ),
                      ),
                    ),
                ]);
              }),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepIntent extends Intent {
  final int direction;
  const _StepIntent(this.direction);
}

/// 悬停时把状态交给 [builder] 的点按区域，用于播放条的歌名与封面、歌手名链接、设置分页列表、分段控件等。
///
/// 与 [DesktopIconButton] 一样可 Tab 聚焦、回车 / 空格触发，键盘聚焦时画 [DesktopFocusRing]
/// （跟随 FocusManager 的高亮模式，鼠标点按不显示）。
/// 指针默认是箭头：HIG 中手形指针只表示链接，按钮、行、分页都用箭头；真正的链接（歌手名、网址）
/// 应传 [cursor] = [SystemMouseCursors.click]。
class DesktopHoverRegion extends StatefulWidget {
  final VoidCallback? onTap;
  final VoidCallback? onSecondaryTap;
  final String? semanticLabel;
  final MouseCursor cursor;

  /// 焦点环的圆角，应与内容底色的圆角一致。
  final BorderRadius focusRadius;
  final Widget Function(BuildContext context, bool hover) builder;
  const DesktopHoverRegion({
    super.key,
    required this.onTap,
    this.onSecondaryTap,
    this.semanticLabel,
    this.cursor = MouseCursor.defer,
    this.focusRadius = const BorderRadius.all(Radius.circular(6)),
    required this.builder,
  });
  @override
  State<DesktopHoverRegion> createState() => _DesktopHoverRegionState();
}

class _DesktopHoverRegionState extends State<DesktopHoverRegion> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: enabled,
      label: widget.semanticLabel,
      // 不可点时（如分段控件中已选中的一段）不进入 Tab 顺序，悬停状态仍照常回调。
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled ? widget.cursor : MouseCursor.defer,
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            widget.onTap?.call();
            return null;
          }),
        },
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onSecondaryTap: widget.onSecondaryTap,
            child: DesktopFocusRing(
              visible: _focus && enabled,
              radius: widget.focusRadius,
              child: widget.builder(context, _hover),
            ),
          ),
        ),
      ),
    );
  }
}

/// PC 界面统一约定：窗口内所有面板（设置、对话框、弹出面板、播放队列）的关闭按钮都放在窗口关闭按钮的同一侧——
/// macOS 红绿灯在左，Windows / Linux 的窗口按钮在右。为 true 表示放在左侧。
bool get desktopCloseLeading => isMacDesktop;

/// 面板的关闭按钮（✕）：26pt 图标按钮，悬停提示带 Esc 快捷键。所有 PC 面板共用，保证样式与位置一致。
class DesktopCloseButton extends StatelessWidget {
  final VoidCallback onTap;
  const DesktopCloseButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => DesktopIconButton(
        label: context.t('desktop_window_close'),
        shortcut: 'Esc',
        size: 26,
        onTap: onTap,
        child: Icon(CupertinoIcons.xmark, size: 13, color: context.theme.tokens.labelSecondary),
      );
}

/// 面板标题栏：44pt 高，标题居中，底部细分隔线；关闭按钮按 [desktopCloseLeading] 放在窗口关闭按钮那一侧，
/// [trailing] 放在另一侧。设置窗口、对话框、弹出面板共用。
class DesktopPanelHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onClose;
  final Widget? trailing;
  final bool divider;
  const DesktopPanelHeader({super.key, required this.title, this.onClose, this.trailing, this.divider = true});

  static const double height = 44;

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    final close = onClose == null ? null : DesktopCloseButton(onTap: onClose!);
    final start = desktopCloseLeading ? close : trailing;
    final end = desktopCloseLeading ? trailing : close;
    return Container(
      height: height,
      decoration: divider ? BoxDecoration(border: Border(bottom: BorderSide(color: tokens.separator, width: 0.5))) : null,
      child: Stack(children: [
        Positioned.fill(
          left: 52,
          right: 52,
          child: Center(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: setDesktopSpText(14), fontWeight: MuseloType.semibold, color: tokens.label),
              ),
            ),
          ),
        ),
        if (start != null) Positioned(left: 10, top: 0, bottom: 0, child: Center(child: start)),
        if (end != null) Positioned(right: 10, top: 0, bottom: 0, child: Center(child: end)),
      ]),
    );
  }
}

/// 桌面布局度量（逻辑像素）。
class DesktopMetrics {
  DesktopMetrics._();

  /// 顶栏高度（返回、搜索框、设置与窗口按钮）。必须与 macOS 统一工具栏高度（52pt，见 MainFlutterWindow.swift）一致，
  /// 红绿灯按钮才能与侧边栏顶部、顶栏控件垂直居中对齐。
  static const double titleBar = 52;

  /// 底部通栏播放条高度（封面与歌名 / 播放控制与进度 / 音量与播放队列）。
  static const double playerBar = 80;
  /// 侧边栏展开与收成图标栏时的宽度。
  static const double sidebar = 216;
  static const double sidebarCollapsed = 64;

  /// 侧边栏外边距。侧边栏贴边停靠（网易云音乐式的整列侧栏），不再浮动内缩，因此为 0。
  static const double inset = 0;

  /// 窗口窄于此宽度时侧边栏自动收成图标栏。
  static const double sidebarAutoCollapse = 980;

  /// macOS 红绿灯按钮占用的宽度，从窗口左缘算起。
  static const double trafficLights = 78;

  /// 播放队列抽屉的宽度。
  static const double queuePanel = 360;
}

/// 桌面分段控件：28pt 高、文字 12pt，选中段实底浮起、悬停浅底，用于同一视图内几种内容间的切换
/// （见 segmented-controls.md）。比手机上占满整行的玻璃分段更紧凑。
class DesktopSegmented<T> extends StatelessWidget {
  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onChanged;
  const DesktopSegmented({super.key, required this.values, required this.selected, required this.labelOf, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    return Container(
      height: 28,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: tokens.searchField, borderRadius: BorderRadius.circular(8), border: Border.all(color: tokens.separator, width: 0.5)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final v in values)
          DesktopHoverRegion(
            onTap: v == selected ? null : () => onChanged(v),
            semanticLabel: labelOf(v),
            builder: (context, hover) => AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: v == selected ? tokens.glassSelection : hover ? tokens.highlight : const Color(0x00000000),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                labelOf(v),
                style: TextStyle(
                  fontSize: setDesktopSpText(12),
                  fontWeight: v == selected ? FontWeight.w600 : FontWeight.w400,
                  color: v == selected ? tokens.label : tokens.labelSecondary,
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// 桌面按钮：30pt 高、文字 13pt。[primary] 为强调色实底（用于主要操作，每处最多一个），
/// 其余为浅底描边按钮（见 buttons.md › Style）。悬停变亮、按下变暗，可 Tab 聚焦、回车 / 空格触发。
class DesktopButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool primary;

  /// 图标与文字的颜色（如已收藏时的红心），只对非 primary 按钮生效。
  final Color? color;
  const DesktopButton({super.key, required this.label, this.icon, required this.onTap, this.primary = false, this.color});

  @override
  State<DesktopButton> createState() => _DesktopButtonState();
}

class _DesktopButtonState extends State<DesktopButton> {
  bool _hover = false;
  bool _pressed = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    final enabled = widget.onTap != null;
    // 主按钮实底用 accentSolid（onAccent 是按它挑选的），而不是为文字对比度加深过的 accent。
    final base = widget.primary ? tokens.accentSolid : tokens.fill;
    final fill = !enabled
        ? base
        : _pressed
            ? Color.lerp(base, const Color(0xFF000000), 0.12)!
            : _hover
                ? (widget.primary ? Color.lerp(base, const Color(0xFFFFFFFF), 0.12)! : tokens.highlight)
                : base;
    final fg = widget.primary ? tokens.onAccent : widget.color ?? tokens.label;
    final radius = BorderRadius.circular(8);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: MouseCursor.defer,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            widget.onTap?.call();
            return null;
          }),
        },
        child: GestureDetector(
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: DesktopFocusRing(
              visible: _focus,
              radius: radius,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: radius,
                  border: widget.primary ? null : Border.all(color: tokens.separator, width: 0.5),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (widget.icon != null) ...[Icon(widget.icon, size: 13, color: fg), const SizedBox(width: 6)],
                  Text(widget.label, style: TextStyle(fontSize: setDesktopSpText(13), fontWeight: FontWeight.w600, color: fg)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
