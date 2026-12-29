import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../common/icon.dart';
import '../common/text.dart';
import '../glass/glass.dart';
import 'ios_checkmark.dart';
import 'ios_switch.dart';
import 'ios_theme.dart';
import '../../theme/tokens/tokens.dart';

/// iOS 分组列表的一组：可选的组头 [header] 与组尾 [footer]（在卡片外），卡片里是以分隔线隔开的行。
class IosSection extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<Widget> children;

  /// 卡片左右内缩；列表已有自己的内缩时传 0。
  final double? inset;
  final EdgeInsetsGeometry? margin;

  const IosSection({
    super.key,
    required this.children,
    this.header,
    this.footer,
    this.inset,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final pad = inset ?? IosMetrics.groupInset;
    final labelPad = EdgeInsetsDirectional.only(
      start: pad + IosMetrics.rowInset,
      end: pad + IosMetrics.rowInset,
    );
    return Padding(
      padding: margin ?? EdgeInsets.only(bottom: scaleSizeH(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (header != null && header!.isNotEmpty)
            Padding(
              padding: labelPad.add(EdgeInsets.only(bottom: scaleSizeH(7))),
              child: Semantics(
                header: true,
                child: MuseloText(
                  header!,
                  size: IosType.ptFootnote,
                  color: IosColors.secondaryLabel(theme),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: IosCard(child: IosRowDivided(children: children)),
          ),
          if (footer != null && footer!.isNotEmpty)
            Padding(
              padding: labelPad.add(EdgeInsets.only(top: scaleSizeH(7))),
              child: MuseloText(
                footer!,
                size: IosType.ptFootnote,
                color: IosColors.secondaryLabel(theme),
              ),
            ),
        ],
      ),
    );
  }
}

/// 分组卡片的底板：不采样背景的玻璃（着色 + 顶部光泽 + 上亮下暗的描边 + 柔和外投影）。
/// 滚动内容里的卡片下面只有页面背景，真背景模糊看不出差别，却要为每张卡拷贝一次背景。
class IosCard extends StatelessWidget {
  final Widget child;
  final double? radius;
  const IosCard({super.key, required this.child, this.radius});

  /// 卡片玻璃的着色浓度：足够承载大段文字，又保留玻璃的通透感。
  static const double tintAmount = 0.62;

  /// [context] 是否已在一张分组卡片里（嵌套内容据此决定是否再画卡片）。
  static bool isInside(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_IosCardScope>() != null;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final r = radius ?? IosMetrics.groupRadius;
    return GlassSurface(
      radius: r,
      blur: false,
      tintAmount: tintAmount,
      shadows: MuseloGlass.cardShadows(theme),
      child: _IosCardScope(child: child),
    );
  }
}

class _IosCardScope extends InheritedWidget {
  const _IosCardScope({required super.child});
  @override
  bool updateShouldNotify(_IosCardScope oldWidget) => false;
}

/// 在子项之间插入发丝分隔线，分隔线左侧留出 rowInset（或 [indent]）。
/// SizedBox 子项视为占位而被跳过；混入 [IosRowNoSeparator] 的行两侧不画分隔线。
class IosRowDivided extends StatelessWidget {
  final List<Widget> children;
  final double? indent;
  const IosRowDivided({super.key, required this.children, this.indent});

  @override
  Widget build(BuildContext context) {
    final visible = children.where((c) => c is! SizedBox).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    final rows = <Widget>[];
    for (var i = 0; i < visible.length; i++) {
      if (i > 0 && visible[i] is! IosRowNoSeparator && visible[i - 1] is! IosRowNoSeparator) {
        rows.add(IosSeparator(indent: indent));
      }
      rows.add(visible[i]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }
}

/// 自带外形的行（如玻璃胶囊按钮）：与相邻行之间不画分隔线。
mixin IosRowNoSeparator on Widget {}

/// 行之间的发丝线（1 物理像素）。
class IosSeparator extends StatelessWidget {
  final double? indent;
  const IosSeparator({super.key, this.indent});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: indent ?? IosMetrics.rowInset),
      child: SizedBox(
        height: IosMetrics.hairline(context),
        child: ColoredBox(color: IosColors.separator(theme)),
      ),
    );
  }
}

/// 列表的一行：至少有标题；右侧可以是数值文字、自定义控件、勾或箭头。有 [onTap] 且未禁用时按下高亮。
class IosRow extends StatefulWidget {
  final String title;
  final String? subtitle;

  /// 标题左侧的图标或色块。
  final Widget? leading;

  /// 右侧数值，次级文字色。
  final String? value;

  /// 右侧自定义控件（开关、分段控件……），可与 [value] 同时存在。
  final Widget? trailing;

  /// 右侧箭头；可点进二级页面的行应为 true。
  final bool chevron;

  /// 右侧勾（单选组里的选中项）。
  final bool checked;

  final VoidCallback? onTap;
  final bool destructive;
  final bool disabled;

  /// 标题用主色（「清空缓存」这类操作行）。
  final bool tinted;

  /// 行最小高度；默认按有无副标题自动取值。
  final double? minHeight;

  /// 标题居中（iOS 里单独成组的主操作行，如「擦除所有内容」）。
  final bool centerTitle;

  /// 自定义标题内容（富文本等），给出时取代 [title] / [subtitle] 的文字渲染。
  final Widget? content;

  const IosRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.value,
    this.trailing,
    this.chevron = false,
    this.checked = false,
    this.onTap,
    this.destructive = false,
    this.disabled = false,
    this.tinted = false,
    this.minHeight,
    this.centerTitle = false,
    this.content,
  });

  @override
  State<IosRow> createState() => _IosRowState();
}

class _IosRowState extends State<IosRow> {
  bool _down = false;

  void _setDown(bool v) {
    if (_down == v || !mounted) return;
    setState(() => _down = v);
  }

  void _tap() {
    if (widget.disabled) return;
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final tappable = widget.onTap != null && !widget.disabled;
    final titleColor = widget.destructive
        ? IosColors.destructive(theme)
        : widget.tinted
        ? IosColors.tint(theme)
        : IosColors.label(theme);
    final minH =
        widget.minHeight ??
        (widget.subtitle != null && widget.subtitle!.isNotEmpty
            ? IosMetrics.rowWithSubtitle
            : IosMetrics.row);

    Widget content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: IosMetrics.rowInset,
        vertical: scaleSizeH(9),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (widget.leading != null) ...[
            widget.leading!,
            SizedBox(width: scaleSizeW(12)),
          ],
          Expanded(
            child:
                widget.content ??
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: widget.centerTitle
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    MuseloText(
                      widget.title,
                      size: IosType.ptBody,
                      color: titleColor,
                      textAlign: widget.centerTitle
                          ? TextAlign.center
                          : TextAlign.start,
                    ),
                    if (widget.subtitle != null &&
                        widget.subtitle!.isNotEmpty) ...[
                      SizedBox(height: scaleSizeH(2)),
                      MuseloText(
                        widget.subtitle!,
                        size: IosType.ptFootnote,
                        color: IosColors.secondaryLabel(theme),
                      ),
                    ],
                  ],
                ),
          ),
          if (widget.value != null && widget.value!.isNotEmpty) ...[
            SizedBox(width: scaleSizeW(8)),
            Flexible(
              fit: FlexFit.tight,
              child: MuseloText(
                widget.value!,
                size: IosType.ptBody,
                color: IosColors.secondaryLabel(theme),
                numberOfLines: 1,
                textAlign: TextAlign.end,
              ),
            ),
          ],
          if (widget.trailing != null) ...[
            SizedBox(width: scaleSizeW(8)),
            widget.trailing!,
          ],
          if (widget.checked) ...[
            SizedBox(width: scaleSizeW(8)),
            IosCheckmark(
              color: IosColors.tint(theme),
              size: IosType.headline,
              strokeWidth: scaleSizeW(2),
            ),
          ],
          if (widget.chevron) ...[
            SizedBox(width: scaleSizeW(6)),
            MuseloIcon(
              'chevron-right',
              size: IosType.ptFootnote,
              color: IosColors.tertiaryLabel(theme),
            ),
          ],
        ],
      ),
    );

    content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minH),
      child: content,
    );
    if (widget.disabled) content = Opacity(opacity: 0.4, child: content);

    if (!tappable) return content;

    return Semantics(
      button: true,
      enabled: !widget.disabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setDown(true),
        onTapUp: (_) => _setDown(false),
        onTapCancel: () => _setDown(false),
        onTap: _tap,
        child: ColoredBox(
          color: _down
              ? IosColors.rowHighlight(theme)
              : MuseloColors.transparent,
          child: content,
        ),
      ),
    );
  }
}

/// 开关行：点整行或开关都会切换。
class IosSwitchRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;

  /// 开关左侧的附加控件（例如帮助问号）。
  final Widget? trailingBefore;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool disabled;

  const IosSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
    this.trailingBefore,
    this.disabled = false,
  });

  @override
  Widget build(BuildContext context) {
    final sw = IosSwitch(
      value: value,
      onChanged: disabled ? null : onChanged,
      semanticLabel: title,
    );
    return IosRow(
      title: title,
      subtitle: subtitle,
      leading: leading,
      disabled: disabled,
      trailing: trailingBefore == null
          ? sw
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [trailingBefore!, sw],
            ),
      onTap: disabled ? null : () => onChanged(!value),
    );
  }
}

/// 把任意内容包成一行：补上行的左右内缩与最小高度，内容由调用方自己渲染。
/// 用于保留原控件（滑块、输入框、自定义勾选内容）的设置项。
class IosRowShell extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? minHeight;
  const IosRowShell({
    super.key,
    required this.child,
    this.padding,
    this.minHeight,
  });

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: minHeight ?? IosMetrics.row),
    child: Padding(
      padding:
          padding ??
          EdgeInsets.symmetric(
            horizontal: IosMetrics.rowInset,
            vertical: scaleSizeH(9),
          ),
      child: child,
    ),
  );
}

/// 单选组：每个选项一行，选中项右侧打勾（对应系统「设置 - 语言」）；点已选中项不触发回调。
class IosSelectSection<T> extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<T> values;
  final T? selected;
  final String Function(T value) labelOf;
  final String? Function(T value)? subtitleOf;
  final ValueChanged<T> onChanged;
  final double? inset;
  final EdgeInsetsGeometry? margin;

  const IosSelectSection({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.header,
    this.footer,
    this.subtitleOf,
    this.inset,
    this.margin,
  });

  @override
  Widget build(BuildContext context) => IosSection(
    header: header,
    footer: footer,
    inset: inset,
    margin: margin,
    children: [
      for (final v in values)
        IosRow(
          key: ValueKey(labelOf(v)),
          title: labelOf(v),
          subtitle: subtitleOf?.call(v),
          checked: v == selected,
          onTap: () {
            if (v == selected) return;
            IosHaptics.selection();
            onChanged(v);
          },
        ),
    ],
  );
}

/// iOS 系统色（浅色 / 深色两套取值），用于设置首页各入口的彩色图标色块。
class IosTileColor {
  final Color light;
  final Color dark;
  const IosTileColor(this.light, this.dark);

  Color of(MuseloTheme theme) => theme.isDark ? dark : light;

  static const blue = IosTileColor(Color(0xFF007AFF), Color(0xFF0A84FF));
  static const green = IosTileColor(Color(0xFF34C759), Color(0xFF30D158));
  static const indigo = IosTileColor(Color(0xFF5856D6), Color(0xFF5E5CE6));
  static const orange = IosTileColor(Color(0xFFFF9500), Color(0xFFFF9F0A));
  static const pink = IosTileColor(Color(0xFFFF2D55), Color(0xFFFF375F));
  static const purple = IosTileColor(Color(0xFFAF52DE), Color(0xFFBF5AF2));
  static const red = IosTileColor(Color(0xFFFF3B30), Color(0xFFFF453A));
  static const teal = IosTileColor(Color(0xFF30B0C7), Color(0xFF40C8E0));
  static const cyan = IosTileColor(Color(0xFF32ADE6), Color(0xFF64D2FF));
  static const mint = IosTileColor(Color(0xFF00C7BE), Color(0xFF63E6E2));
  static const brown = IosTileColor(Color(0xFFA2845E), Color(0xFFAC8E68));
  static const gray = IosTileColor(Color(0xFF8E8E93), Color(0xFF8E8E93));
}

/// 设置类列表行首的图标色块（iOS「设置」样式的圆角方块）。
///
/// 默认底色取当前主题的强调色、图标取其上的对比色，换主题时整套设置页一起变；[muted] 为 true（未选中的项）时
/// 用强调色淡底与强调色图标，仍跟随主题。指定 [color] 时改用该 iOS 系统色底 + 白色图标（设置首页入口），
/// 并带极轻的自上而下渐变，接近 iOS 原生图标质感。
class IosIconTile extends StatelessWidget {
  final IconData icon;
  final bool muted;
  final IosTileColor? color;

  /// 边长，单位 pt，按屏幕缩放。
  final double size;
  const IosIconTile(this.icon, {super.key, this.muted = false, this.size = 29, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final d = scaleSizeW(size);
    final shape = RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.scaled(d * 0.24)));
    final tile = color?.of(theme);
    if (tile != null) {
      return Container(
        width: d,
        height: d,
        decoration: ShapeDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(tile, const Color(0xFFFFFFFF), 0.12)!, tile],
          ),
          shape: shape,
        ),
        child: Icon(icon, size: d * 0.6, color: const Color(0xFFFFFFFF)),
      );
    }
    return Container(
      width: d,
      height: d,
      decoration: ShapeDecoration(color: muted ? theme.tokens.accentWash : theme.tokens.accentSolid, shape: shape),
      child: Icon(icon, size: d * 0.6, color: muted ? theme.tokens.accent : theme.tokens.onAccent),
    );
  }
}
