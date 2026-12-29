import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/button.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_chip.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/pixel_ratio.dart';

/// 分类面板中的一个分组：小标题行（可带图标与右侧操作）+ 自动换行的胶囊区。
class TagGroup extends StatelessWidget {
  final String name;
  final List<Widget> children;

  /// 分组标题前的图标（首页分类用房子，热门分组用火焰）。
  final IconData? icon;

  /// 标题行右侧的操作。
  final Widget? trailing;

  /// 没有标签时显示在胶囊区域的说明。
  final String? emptyText;
  const TagGroup({super.key, required this.name, required this.children, this.icon, this.trailing, this.emptyText});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final inset = IosMetrics.groupInset;
    return Padding(
      padding: EdgeInsets.only(bottom: MuseloSpace.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (name.isNotEmpty || trailing != null)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(inset + MuseloSpace.xs, 0, inset, MuseloSpace.sm),
            child: Row(children: [
              if (icon != null) ...[
                Icon(icon, size: scaleSizeW(13), color: IosColors.secondaryLabel(theme)),
                SizedBox(width: MuseloSpace.xs),
              ],
              Expanded(
                child: Semantics(
                  header: true,
                  child: MuseloText(
                    name,
                    size: IosType.ptFootnote,
                    fontWeight: MuseloType.semibold,
                    color: IosColors.secondaryLabel(theme),
                    numberOfLines: 1,
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ]),
          ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: children.isEmpty && emptyText != null
              ? Padding(
                  padding: EdgeInsets.symmetric(horizontal: MuseloSpace.xs, vertical: MuseloSpace.sm),
                  child: MuseloText(emptyText!, size: IosType.ptFootnote, color: IosColors.tertiaryLabel(theme)),
                )
              : Wrap(spacing: MuseloSpace.sm, runSpacing: MuseloSpace.sm, children: children),
        ),
      ]),
    );
  }
}

/// 分组标题行右侧的文字按钮（如 iOS 的「编辑」「完成」）。
class TagGroupAction extends StatelessWidget {
  final String label;
  final bool bold;
  final VoidCallback onPress;
  const TagGroupAction({super.key, required this.label, required this.onPress, this.bold = false});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: label,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.5,
        onPress: onPress,
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: MuseloSpace.md),
          child: MuseloText(
            label,
            size: IosType.ptFootnote + 1,
            fontWeight: bold ? MuseloType.semibold : MuseloType.regular,
            color: IosColors.tint(theme),
            numberOfLines: 1,
          ),
        ),
      ),
    );
  }
}

/// 分类胶囊的显示模式。
enum TagChipMode {
  /// 普通选择；[TagChip.active] 表示当前分类。
  select,

  /// 编辑中，不在首页：前置 +。
  add,

  /// 编辑中，已在首页：主色描边 + ✓，再点移除。
  added,

  /// 编辑首页分类：左上角红色 −，点按移除。
  remove,
}

/// 分类胶囊，外观随 [mode] 变化（见 [TagChipMode]）。
class TagChip extends StatelessWidget {
  final String label;
  final bool active;
  final TagChipMode mode;
  final VoidCallback onPress;

  /// 选中后仍可点按（多条件筛选：再点一次取消）；否则选中项不可再点。
  final bool toggleable;
  const TagChip({super.key, required this.label, this.active = false, this.mode = TagChipMode.select, required this.onPress, this.toggleable = false});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final tint = IosColors.tint(theme);
    final selected = mode == TagChipMode.select && active;
    final Color fg;
    final Color bg;
    ShapeBorder shape = const StadiumBorder();
    IconData? lead;
    switch (mode) {
      case TagChipMode.select:
        final c = IosChip.colorsOf(theme, selected);
        fg = c.fg;
        bg = c.bg;
        shape = StadiumBorder(side: c.side);
        if (selected) lead = CupertinoIcons.checkmark_alt;
      case TagChipMode.add:
        fg = theme.tokens.label;
        bg = theme.tokens.fill;
        lead = CupertinoIcons.plus;
      case TagChipMode.added:
        fg = tint;
        bg = theme.tokens.selectedBackground;
        shape = StadiumBorder(side: BorderSide(color: tint.withValues(alpha: 0.5)));
        lead = CupertinoIcons.checkmark_alt;
      case TagChipMode.remove:
        fg = theme.tokens.label;
        bg = theme.tokens.fill;
    }
    final chip = AnimatedContainer(
      duration: MuseloMotion.of(context, MuseloMotion.control),
      curve: MuseloMotion.standardCurve,
      height: scaleSizeH(34),
      padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md + 2),
      decoration: ShapeDecoration(color: bg, shape: shape),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (lead != null) ...[
          Icon(lead, size: scaleSizeW(14), color: mode == TagChipMode.add ? tint : fg),
          SizedBox(width: MuseloSpace.xs),
        ],
        MuseloText(
          label,
          size: IosType.ptSubhead,
          fontWeight: selected || mode == TagChipMode.added ? MuseloType.semibold : MuseloType.regular,
          color: fg,
          numberOfLines: 1,
        ),
      ]),
    );
    return Semantics(
      button: true,
      selected: selected || mode == TagChipMode.added,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.6,
        onPress: selected && !toggleable ? null : onPress,
        child: mode != TagChipMode.remove
            ? chip
            : Stack(clipBehavior: Clip.none, children: [
                chip,
                Positioned(
                  left: -scaleSizeW(5),
                  top: -scaleSizeW(5),
                  child: Container(
                    decoration: BoxDecoration(color: theme.tokens.background, shape: BoxShape.circle),
                    child: Icon(CupertinoIcons.minus_circle_fill, size: scaleSizeW(18), color: IosColors.destructive(theme)),
                  ),
                ),
              ]),
      ),
    );
  }
}
