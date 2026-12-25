import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../utils/native_modules/accessibility_prefs.dart' show reduceTransparency;
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../common/button.dart' show ButtonHitBox;
import '../common/icon.dart';
import '../common/text.dart';
import '../ios/ios_theme.dart' show IosHaptics;

/// 玻璃材质的公共取值：投影、前景色、背景模糊与着色浓度，均从当前主题的玻璃样式派生。
class MuseloGlass {
  MuseloGlass._();

  /// 浮动玻璃的外投影；主题关闭投影时为空。
  static List<BoxShadow> shadows(MuseloTheme theme) => !theme.glass.shadow
      ? const []
      : [BoxShadow(color: theme.tokens.shadow, blurRadius: MuseloSpace.ptXxl, offset: const Offset(0, 10))];

  /// 滚动内容里玻璃卡片的投影：更柔和、更近，只用来把卡片从背景上托起。
  static List<BoxShadow> cardShadows(MuseloTheme theme) => !theme.glass.shadow
      ? const []
      : [
        BoxShadow(color: theme.tokens.shadow.withValues(alpha: theme.tokens.shadow.a * 0.55), blurRadius: MuseloSpace.ptLg, offset: const Offset(0, 4)),
      ];

  /// 玻璃上的前景色（文字 / 图标），以及次要前景色与强调色。
  static Color foreground(MuseloTheme theme) => theme.tokens.label;
  static Color foregroundMuted(MuseloTheme theme) => theme.tokens.labelSecondary;
  static Color accent(MuseloTheme theme) => theme.tokens.accent;

  /// 选中指示器等「玻璃里的色块」：中性底主题为中性灰，有色主题为主色淡色。
  static Color accentWash(MuseloTheme theme) => theme.tokens.glassSelection;

  /// 按下玻璃按钮时叠在玻璃内容上的高光。
  static Color pressHighlight(MuseloTheme theme) => theme.tokens.pressHighlight;

  /// 当前上下文应使用的玻璃样式。系统开启「增强对比度」（iOS Increase Contrast，Flutter 经
  /// [MediaQueryData.highContrast] 暴露）或「降低透明度」（Flutter 不暴露，由原生上报到 [reduceTransparency]）时
  /// 退回不透明面板，让玻璃不再透出背景、保证前景可读；其余情况沿用主题玻璃样式。
  ///
  /// [reduceTransparency] 是全局通知器而不是 InheritedWidget：玻璃组件需自己监听才能在开关变化时重建
  /// （见 [_ReduceTransparencyScope]）；没有监听的地方在下次重建时生效。
  static MuseloGlassStyle styleOf(BuildContext context, MuseloTheme theme) =>
      MediaQuery.highContrastOf(context) || reduceTransparency.value ? theme.glass.opaque : theme.glass;

  /// 背景模糊滤镜；主题为扁平或模糊半径为 0 时返回 null（此时不采样背景）。
  static ui.ImageFilter? backdrop(MuseloTheme theme, [MuseloGlassStyle? style]) {
    final g = style ?? theme.glass;
    if (!g.samplesBackdrop) return null;
    return ui.ImageFilter.blur(sigmaX: g.blur, sigmaY: g.blur, tileMode: TileMode.clamp);
  }

  /// 玻璃填充色。[tintAmount] 0 → 通透，1 → 几乎不透明；传入 [tint] 时以它的不透明度为基准。
  /// 最终透明度再经玻璃样式调整（例如不透明模式）。
  static Color fill(MuseloTheme theme, double tintAmount, {Color? tint, MuseloGlassStyle? style}) {
    final base = tint ?? theme.tokens.glassTint;
    final t = tintAmount.clamp(0.0, 1.0);
    final a = theme.isDark ? 0.42 + 0.42 * t : 0.46 + 0.44 * t;
    final raw = tint == null ? a : (base.a * (0.6 + 0.4 * t)).clamp(0.0, 1.0);
    return base.withValues(alpha: (style ?? theme.glass).alpha(raw));
  }
}

// 监听系统「降低透明度」开关：它来自原生通知器而不是 MediaQuery，自己不会触发重建；
// 会采样背景的玻璃组件包一层，开关一变就在不透明与玻璃之间切换。
class _ReduceTransparencyScope extends StatelessWidget {
  final WidgetBuilder builder;
  const _ReduceTransparencyScope({required this.builder});

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<bool>(valueListenable: reduceTransparency, builder: (context, _, _) => builder(context));
}

/// 玻璃按钮的按压逻辑（按下态、点击、长按）。
///
/// 不对玻璃本身做 Opacity / 变形：半透明图层里的背景模糊会读到错误的背景，表现为按压时材质发灰闪烁、
/// 边缘错位。玻璃形状始终不变，只把玻璃里的内容轻微缩小并叠一层高光（见 [GlassPressContent]）。
class GlassPressable extends StatefulWidget {
  final Widget Function(BuildContext context, bool pressed) builder;
  final VoidCallback? onPress;
  final VoidCallback? onLongPress;
  final bool disabled;

  /// 轻点时是否有触感反馈。默认关闭：HIG 不建议普通按钮轻点发出触感，只有确有意义的选择变化
  /// （如切换选中态）才传 true。长按打开菜单始终有反馈。
  final bool haptic;
  const GlassPressable({super.key, required this.builder, this.onPress, this.onLongPress, this.disabled = false, this.haptic = false});

  @override
  State<GlassPressable> createState() => _GlassPressableState();
}

class _GlassPressableState extends State<GlassPressable> {
  bool _pressed = false;

  void _set(bool v) {
    if (_pressed != v && mounted) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !widget.disabled && (widget.onPress != null || widget.onLongPress != null);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      onTap: enabled && widget.onPress != null
          ? () {
              if (widget.haptic) IosHaptics.selection();
              widget.onPress!();
            }
          : null,
      onLongPress: enabled && widget.onLongPress != null
          ? () {
              _set(false);
              IosHaptics.medium();
              widget.onLongPress!();
            }
          : null,
      child: widget.builder(context, _pressed && enabled),
    );
  }
}

/// 玻璃内部的按压态：内容缩小并在形状内叠高光；[disabled] 时只淡化内容，不淡化玻璃。
class GlassPressContent extends StatelessWidget {
  final bool pressed;
  final bool disabled;
  final ShapeBorder shape;
  final Widget child;
  const GlassPressContent({super.key, required this.pressed, required this.shape, required this.child, this.disabled = false});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final fast = MuseloMotion.of(context, MuseloMotion.fast);
    return Stack(fit: StackFit.passthrough, alignment: Alignment.center, children: [
      Positioned.fill(
        child: IgnorePointer(
          child: AnimatedOpacity(
            opacity: pressed ? 1 : 0,
            duration: fast,
            child: DecoratedBox(decoration: ShapeDecoration(color: MuseloGlass.pressHighlight(theme), shape: shape)),
          ),
        ),
      ),
      AnimatedScale(
        scale: pressed ? 0.9 : 1,
        duration: fast,
        curve: pressed ? Curves.easeOut : Curves.easeOutBack,
        child: disabled ? Opacity(opacity: 0.4, child: child) : child,
      ),
    ]);
  }
}

/// 弹窗 / 菜单 / 面板等承载大量文字的玻璃：着色更重以保证可读性。
class GlassPanel {
  GlassPanel._();
  static const double tintAmount = 0.82;
}

class _GlassLayerScope extends InheritedWidget {
  final double tintAmount;
  const _GlassLayerScope({required this.tintAmount, required super.child});
  @override
  bool updateShouldNotify(_GlassLayerScope oldWidget) => oldWidget.tintAmount != tintAmount;
}

/// 共享一次背景拷贝的玻璃图层（BackdropGroup）；[tintAmount] 作为其下 grouped 玻璃的默认浓度。
class GlassLayer extends StatelessWidget {
  final Widget child;
  final double tintAmount;
  const GlassLayer({super.key, required this.child, this.tintAmount = 0.35});

  @override
  Widget build(BuildContext context) => BackdropGroup(
        child: _GlassLayerScope(tintAmount: tintAmount, child: child),
      );
}

const double _defaultRadius = MuseloRadius.ptPanel;

// 标记「已在一块玻璃里」，内层 GlassSurface 据此跳过背景模糊。只做存在性查询
// （getInheritedWidgetOfExactType，不建立依赖），所以永不通知。
class _GlassSurfaceScope extends InheritedWidget {
  const _GlassSurfaceScope({required super.child});
  @override
  bool updateShouldNotify(_GlassSurfaceScope oldWidget) => false;
}

/// 一块玻璃：着色、光泽、描边、可选背景模糊与外投影。默认是圆角超椭圆（[radius]），也可传入任意 [shape]。
class GlassSurface extends StatelessWidget {
  final Widget child;
  final double radius;
  final ShapeBorder? shape;

  /// 加入最近的 [GlassLayer]：共享背景拷贝，并沿用图层的 tintAmount。
  final bool grouped;
  final bool shadow;
  final Color? tint;
  final double tintAmount;

  /// 使用独立的背景拷贝（弹窗 / 菜单 / 面板）。不能加入调用方所在的 GlassLayer，
  /// 否则会与图层里其它玻璃共用一份背景，看不到自己下面的内容。
  final bool ownLayer;

  /// 为 false 时不采样背景，只画玻璃材质（着色、光泽、边缘）。用于滚动内容里的卡片与卡片内的按钮——
  /// 它们下面只有纯色背景，背景模糊看不出区别，却要为每块玻璃拷贝一次背景。
  final bool blur;

  /// 自定义外投影；默认用浮动玻璃的投影。
  final List<BoxShadow>? shadows;
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = _defaultRadius,
    this.shape,
    this.grouped = false,
    this.shadow = true,
    this.tint,
    this.tintAmount = 0.35,
    this.ownLayer = false,
    this.blur = true,
    this.shadows,
  });

  /// 是否已在一块玻璃里（弹窗、卡片）。玻璃按钮据此不再采样背景：下面已是模糊过的玻璃，再模糊一次看不出区别，
  /// 却要多拷贝一次背景并让材质发灰。只做存在性查询，不建立依赖。
  static bool isInside(BuildContext context) => context.getInheritedWidgetOfExactType<_GlassSurfaceScope>() != null;

  @override
  Widget build(BuildContext context) => _ReduceTransparencyScope(builder: _build);

  Widget _build(BuildContext context) {
    final theme = context.theme;
    // 未指定圆角时用面板圆角并跟随主题圆角系数；调用方显式传入的值视为最终尺寸。
    final r = radius == _defaultRadius ? MuseloRadius.scaled(_defaultRadius) : radius;
    final s = shape ?? RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(r));
    final layer = context.dependOnInheritedWidgetOfExactType<_GlassLayerScope>();
    final amount = grouped && layer != null ? layer.tintAmount : tintAmount;
    final style = MuseloGlass.styleOf(context, theme);
    final filter = MuseloGlass.backdrop(theme, style);
    final content = CustomPaint(
      painter: _GlassMaterialPainter(
        shape: s,
        fill: MuseloGlass.fill(theme, amount, tint: tint, style: style),
        dark: theme.isDark,
        sheen: style.sheen && !style.flat,
        stroke: style.stroke,
        textDirection: Directionality.maybeOf(context),
      ),
      child: _GlassSurfaceScope(child: child),
    );
    Widget glass = ClipPath(
      clipper: ShapeBorderClipper(shape: s, textDirection: Directionality.maybeOf(context)),
      child: !blur || filter == null
          ? content
          : ownLayer || layer == null
              ? BackdropFilter(filter: filter, child: content)
              : BackdropFilter.grouped(filter: filter, child: content),
    );
    if (shadow && style.shadow) {
      glass = CustomPaint(
        painter: _GlassShadowPainter(shape: s, shadows: shadows ?? MuseloGlass.shadows(theme), textDirection: Directionality.maybeOf(context)),
        child: glass,
      );
    }
    return glass;
  }
}

/// 贴边的通栏玻璃（页面顶栏）：矩形、无投影，列表从其下滚过时模糊透出；底边一条细分隔线。
class GlassBar extends StatelessWidget {
  final Widget child;
  final double tintAmount;
  const GlassBar({super.key, required this.child, this.tintAmount = 0.45});

  @override
  Widget build(BuildContext context) => _ReduceTransparencyScope(builder: _build);

  Widget _build(BuildContext context) {
    final theme = context.theme;
    final style = MuseloGlass.styleOf(context, theme);
    final filter = MuseloGlass.backdrop(theme, style);
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: MuseloGlass.fill(theme, tintAmount, style: style),
        border: Border(bottom: BorderSide(color: theme.tokens.border, width: 0.5)),
      ),
      child: child,
    );
    if (filter == null) return box;
    return ClipRect(child: BackdropFilter(filter: filter, child: box));
  }
}

/// iOS 滚动边缘式顶栏（scroll edge effect）：内容停在顶部时完全透明，顶栏元素直接落在页面上；内容滚到它下面时，
/// 背景模糊与主题着色随动效淡入。底边不画硬分隔线，而是向下延伸 [feather] 高度的渐隐着色，让滚上来的内容
/// 柔和地没入顶栏。
///
/// 渐隐带画在自身尺寸之外，不参与布局与命中测试，父级 Stack 不能裁掉它。
class GlassScrollEdgeBar extends StatelessWidget {
  final Widget child;
  final bool scrolled;
  final double tintAmount;
  final double feather;
  const GlassScrollEdgeBar({super.key, required this.child, required this.scrolled, this.tintAmount = 0.7, this.feather = 22});

  @override
  Widget build(BuildContext context) => _ReduceTransparencyScope(builder: _build);

  Widget _build(BuildContext context) {
    final theme = context.theme;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: scrolled ? 1.0 : 0.0),
      duration: MuseloMotion.of(context, MuseloMotion.control),
      curve: MuseloMotion.standardCurve,
      child: child,
      builder: (context, t, child) {
        if (t <= 0) return child!;
        final style = MuseloGlass.styleOf(context, theme);
        final base = MuseloGlass.fill(theme, tintAmount, style: style);
        final fill = base.withValues(alpha: base.a * t);
        final g = style;
        Widget box = DecoratedBox(decoration: BoxDecoration(color: fill), child: child);
        if (g.samplesBackdrop) {
          final sigma = g.blur * t;
          box = ClipRect(child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp), child: box));
        }
        return CustomPaint(painter: _EdgeFeatherPainter(fill, scaleSizeH(feather)), child: box);
      },
    );
  }
}

// 在自身下边缘之外画一条从 color 到透明的渐隐带。
class _EdgeFeatherPainter extends CustomPainter {
  final Color color;
  final double height;
  _EdgeFeatherPainter(this.color, this.height);

  @override
  void paint(Canvas canvas, Size size) {
    if (height <= 0 || color.a <= 0) return;
    final rect = Rect.fromLTWH(0, size.height, size.width, height);
    canvas.drawRect(
      rect,
      Paint()..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, [color, color.withValues(alpha: 0)]),
    );
  }

  @override
  bool shouldRepaint(covariant _EdgeFeatherPainter old) => old.color != color || old.height != height;
}

// 着色 + 顶部光泽 + 上亮下暗的渐变描边；浅色模式另加一圈极淡的暗色外描边。
class _GlassMaterialPainter extends CustomPainter {
  final ShapeBorder shape;
  final Color fill;
  final bool dark;
  final bool sheen;
  final bool stroke;
  final TextDirection? textDirection;
  _GlassMaterialPainter({required this.shape, required this.fill, required this.dark, this.sheen = true, this.stroke = true, this.textDirection});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final path = shape.getOuterPath(rect, textDirection: textDirection);
    canvas.drawPath(path, Paint()..color = fill);

    if (sheen) {
      // 光泽只覆盖顶部最多 120px 的 60%。
      final sheenH = size.height.clamp(0.0, 120.0);
      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            rect.topCenter,
            Offset(rect.center.dx, sheenH * 0.6),
            [Color(dark ? 0x14FFFFFF : 0x40FFFFFF), const Color(0x00FFFFFF)],
          ),
      );
    }

    const w = 1.0;
    if (!dark) {
      canvas.drawPath(
        shape.getOuterPath(rect.deflate(w / 2), textDirection: textDirection),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..color = const Color(0x12000000),
      );
    }
    final inner = rect.deflate(w * 1.5);
    if (!stroke || inner.isEmpty) return;
    canvas.drawPath(
      shape.getOuterPath(inner, textDirection: textDirection),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          dark
              ? const [Color(0x47FFFFFF), Color(0x0FFFFFFF), Color(0x1FFFFFFF)]
              : const [Color(0xE6FFFFFF), Color(0x40FFFFFF), Color(0x80FFFFFF)],
          const [0.0, 0.55, 1.0],
        ),
    );
  }

  @override
  bool shouldRepaint(_GlassMaterialPainter old) =>
      old.shape != shape ||
      old.fill != fill ||
      old.dark != dark ||
      old.sheen != sheen ||
      old.stroke != stroke ||
      old.textDirection != textDirection;
}

// 只画在形状外侧的投影：内侧挖空，半透明玻璃下面不会透出灰色阴影。
class _GlassShadowPainter extends CustomPainter {
  final ShapeBorder shape;
  final List<BoxShadow> shadows;
  final TextDirection? textDirection;
  _GlassShadowPainter({required this.shape, required this.shadows, this.textDirection});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final path = shape.getOuterPath(rect, textDirection: textDirection);
    canvas.save();
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect.inflate(200))
      ..addPath(path, Offset.zero);
    canvas.clipPath(outside);
    for (final s in shadows) {
      final p = shape.getOuterPath(rect.shift(s.offset).inflate(s.spreadRadius), textDirection: textDirection);
      canvas.drawPath(p, s.toPaint());
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlassShadowPainter old) => old.shape != shape || old.shadows != shadows || old.textDirection != textDirection;
}

/// 圆形玻璃图标按钮。[icon] 为 Muselo 图标名，或传 [iconData]（Cupertino 图标）。
/// 视觉直径小于最小点按尺寸时，点按区仍撑到 [MuseloSize.touchTarget]。
class GlassIconButton extends StatelessWidget {
  final String icon;
  final IconData? iconData;
  final VoidCallback? onPress;
  final double size;
  final double iconSize;
  final Color? color;
  final String? semanticLabel;
  final bool shadow;
  const GlassIconButton(this.icon, {super.key, this.iconData, this.onPress, this.size = MuseloSize.ptIconButton, this.iconSize = MuseloIconSize.md, this.color, this.semanticLabel, this.shadow = true});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final d = scaleSizeW(size);
    final hit = d < MuseloSize.touchTarget ? MuseloSize.touchTarget : d;
    final fg = color ?? MuseloGlass.foreground(theme);
    return Semantics(
      button: true,
      enabled: onPress != null,
      label: semanticLabel,
      child: GlassPressable(
        onPress: onPress,
        builder: (context, pressed) => SizedBox.square(
          dimension: hit,
          child: Center(
            child: GlassSurface(
              shape: const CircleBorder(),
              shadow: shadow,
              child: SizedBox.square(
                dimension: d,
                child: GlassPressContent(
                  pressed: pressed,
                  shape: const CircleBorder(),
                  child: Center(
                    child: ExcludeSemantics(
                      child: iconData != null
                          ? Icon(iconData, size: scaleSizeW(iconSize + 2), color: fg)
                          : MuseloIcon(icon, size: iconSize, color: fg),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 胶囊形玻璃文字按钮（弹窗按钮、操作按钮）。
///   [primary]     主色着色玻璃（iOS「prominent glass」），文字用主色
///   [destructive] 红色着色玻璃，文字用红色
///   [expand]      撑满可用宽度
///   [blur]        为 false 时不采样背景（放在卡片里时）
///   [color]       自定义着色（如「已收藏」用粉红），优先于 primary / destructive
/// 形状、主要按钮的填充 / 字重 / 颜色，以及普通按钮的填充由主题脚本的 `buttons` 决定（[MuseloButtonStyle]）。
class GlassPillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPress;
  final bool primary;
  final bool destructive;
  final bool disabled;
  final bool expand;
  final bool blur;
  final IconData? icon;
  final double height;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  const GlassPillButton(
    this.label, {
    super.key,
    this.onPress,
    this.primary = false,
    this.destructive = false,
    this.disabled = false,
    this.expand = false,
    this.blur = true,
    this.icon,
    this.height = MuseloSize.ptPillButton,
    this.padding,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final style = theme.buttons;
    final h = scaleSizeH(height);
    final custom = color;
    final accentAction = primary && !destructive && custom == null;
    final secondaryAction = !primary && !destructive && custom == null;
    // 主要按钮的填充与颜色由主题脚本的 buttons（muselo.buttons）决定。
    final solid = accentAction && style.fill == MuseloButtonFill.solid;
    final Color fg;
    if (custom != null) {
      fg = custom;
    } else if (destructive) {
      fg = theme.tokens.destructive;
    } else if (accentAction) {
      fg = style.foreground ?? (solid ? theme.tokens.onAccent : theme.tokens.accent);
    } else {
      fg = MuseloGlass.foreground(theme);
    }
    final Color? tint;
    if (custom != null) {
      tint = custom.withValues(alpha: theme.isDark ? 0.24 : 0.14);
    } else if (destructive) {
      tint = theme.tokens.destructive.withValues(alpha: theme.isDark ? 0.22 : 0.12);
    } else if (accentAction) {
      tint = style.background ??
          switch (style.fill) {
            MuseloButtonFill.tinted => theme.tokens.accentWash,
            MuseloButtonFill.solid => theme.tokens.accentSolid,
            MuseloButtonFill.outline => null,
          };
    } else {
      tint = style.secondary == MuseloButtonSecondaryFill.tinted ? theme.tokens.fill : null;
    }
    final Color? outline = accentAction && style.fill == MuseloButtonFill.outline
        ? (style.foreground ?? theme.tokens.accent)
        : secondaryAction && style.secondary == MuseloButtonSecondaryFill.outline
            ? theme.tokens.separator
            : null;
    final radius = style.cornerRadius(h, scaleSizeW);
    final shape = style.shape == MuseloButtonShape.capsule
        ? const StadiumBorder() as OutlinedBorder
        : RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius));
    final text = MuseloText(
      label,
      size: MuseloType.ptText,
      fontWeight: secondaryAction ? null : (accentAction ? style.weight : MuseloType.semibold),
      color: fg,
      numberOfLines: 1,
    );
    final body = SizedBox(
      height: h,
      width: expand ? double.infinity : null,
      child: Padding(
        padding: padding ?? EdgeInsets.symmetric(horizontal: MuseloSpace.xl),
        child: Center(
          widthFactor: expand ? null : 1,
          child: icon == null
              ? text
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: scaleSizeW(17), color: fg),
                  SizedBox(width: MuseloSpace.xs),
                  Flexible(child: text),
                ]),
        ),
      ),
    );
    return Semantics(
      button: true,
      enabled: !disabled && onPress != null,
      child: GlassPressable(
        onPress: onPress,
        disabled: disabled,
        // 胶囊视觉高 40pt，点按区撑到 44pt（桌面 28pt）。
        builder: (context, pressed) => ButtonHitBox(
          expand: expand,
          child: GlassSurface(
          radius: radius,
          shadow: false,
          // 玻璃叠玻璃时不再模糊（见 GlassSurface.isInside）。
          blur: blur && !GlassSurface.isInside(context),
          tint: tint,
          // 实色底不透出背景；禁用时改回半透明，与可点状态区分开。
          tintAmount: solid && !disabled ? 1 : 0.35,
          child: DecoratedBox(
            // 描边画在按压缩放之外，按下时边框不跟着缩。
            position: DecorationPosition.foreground,
            decoration: outline == null
                ? const BoxDecoration()
                : ShapeDecoration(shape: shape.copyWith(side: BorderSide(color: disabled ? outline.withValues(alpha: outline.a * 0.4) : outline, width: 1.2))),
            child: GlassPressContent(
              pressed: pressed,
              disabled: disabled,
              shape: shape,
              child: body,
            ),
          ),
        ),
        ),
      ),
    );
  }
}

/// 顶栏与下方列表分开布局时的滚动边缘效果：[ScrollEdgeBody] 写入列表是否已滚动，[ScrollEdgeHeader] 读取后淡入材质，
/// [ScrollEdgeBody] 再在列表顶端画同色渐隐边，整体效果与 [GlassScrollEdgeBar] 浮在列表上时一致（HIG layout › Scroll edge effect）。
class ScrollEdgeController extends ValueNotifier<bool> {
  ScrollEdgeController() : super(false);
}

/// 顶栏：内容在顶部时透明，列表滚动后显现材质。不画渐隐边，渐隐边由 [ScrollEdgeBody] 画在列表上方。
class ScrollEdgeHeader extends StatelessWidget {
  final ScrollEdgeController controller;
  final Widget child;
  const ScrollEdgeHeader({super.key, required this.controller, required this.child});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: controller,
        child: child,
        builder: (context, scrolled, child) => GlassScrollEdgeBar(scrolled: scrolled, feather: 0, child: child!),
      );
}

/// 列表区：监听最近一层纵向滚动（只看 depth 0），并在顶端叠一条不拦截点按的渐隐边。
class ScrollEdgeBody extends StatelessWidget {
  final ScrollEdgeController controller;
  final Widget child;
  final double tintAmount;
  final double feather;
  const ScrollEdgeBody({super.key, required this.controller, required this.child, this.tintAmount = 0.7, this.feather = 22});

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    controller.value = n.metrics.pixels > 0.5;
    return false;
  }

  @override
  Widget build(BuildContext context) => _ReduceTransparencyScope(builder: _build);

  Widget _build(BuildContext context) {
    final theme = context.theme;
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Stack(children: [
        Positioned.fill(child: child),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 0,
          child: IgnorePointer(
            child: ValueListenableBuilder<bool>(
              valueListenable: controller,
              builder: (context, scrolled, _) => TweenAnimationBuilder<double>(
                tween: Tween(end: scrolled ? 1.0 : 0.0),
                duration: MuseloMotion.of(context, MuseloMotion.control),
                curve: MuseloMotion.standardCurve,
                builder: (context, t, _) {
                  if (t <= 0) return const SizedBox.shrink();
                  final base = MuseloGlass.fill(theme, tintAmount, style: MuseloGlass.styleOf(context, theme));
                  return CustomPaint(painter: _EdgeFeatherPainter(base.withValues(alpha: base.a * t), scaleSizeH(feather)));
                },
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
