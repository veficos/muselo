import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../common/button.dart';
import '../common/text.dart';
import '../glass/glass.dart';
import 'ios_theme.dart';
import '../../desktop/shell/controls.dart' show DesktopIconButton;
import '../../utils/platform_features.dart' show isDesktopPlatform;

/// 顶栏右侧的一个操作。
class IosHeaderAction {
  final IconData icon;
  final String label;
  final VoidCallback onPress;

  /// 按钮右上角的角标（如下载数量）；自身负责显隐
  final Widget? badge;

  /// 图标颜色（如已收藏的红心）；不传用各样式的默认色
  final Color? color;
  const IosHeaderAction(this.icon, this.label, this.onPress, {this.badge, this.color});
}

/// 一级页面（搜索、排行榜、我的列表、设置等）共用的顶栏：左侧大标题（传 [onTitlePress] 时带下拉箭头、轻点切换），右侧一组操作按钮。
/// 标题字号、箭头、间距在各页完全一致；按钮外观由主题 controls.headerButtons 决定（玻璃圆钮或纯主色图标），
/// controls.headerTiles 打开时在标题前显示 [tile]。
class IosTabHeader extends StatelessWidget {
  final String title;
  final String semanticLabel;

  /// 为 null 时标题只是静态的大标题：不显示下拉箭头，也不可点。
  final VoidCallback? onTitlePress;
  final VoidCallback? onTitleLongPress;

  /// 标题前的彩色图标块（仅主题打开 headerTiles 时显示）。
  final Widget? tile;

  /// 取代下拉箭头的状态指示（如加载中的菊花）。
  final Widget? indicator;
  final List<IosHeaderAction> actions;

  /// 自定义的额外尾部组件（放在操作按钮之前，例如需要挂载弹窗的按钮）。
  final Widget? trailing;

  /// 二级视图的返回：在标题前显示返回箭头。
  final VoidCallback? onBack;
  final String? backLabel;
  const IosTabHeader({
    super.key,
    required this.title,
    required this.semanticLabel,
    this.onTitlePress,
    this.onTitleLongPress,
    this.tile,
    this.indicator,
    this.actions = const [],
    this.trailing,
    this.onBack,
    this.backLabel,
  });

  /// 桌面：标题更大（26pt）、上下留白更多，左边与歌曲表格对齐。
  static double get height => isDesktopPlatform ? 64 : scaleSizeH(52);

  @override
  Widget build(BuildContext context) {
    if (isDesktopPlatform) return _buildDesktop(context);
    final theme = context.theme;
    final style = theme.controls;
    return SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: onBack == null ? IosMetrics.groupInset : MuseloSpace.xs, end: MuseloSpace.sm),
        child: Row(children: [
          if (onBack != null)
            Semantics(
              button: true,
              label: backLabel ?? '',
              excludeSemantics: true,
              child: MuseloTouchableOpacity(
                activeOpacity: 0.4,
                onPress: () {
                  onBack!();
                },
                child: SizedBox(
                  width: scaleSizeW(MuseloSize.ptTouchTarget),
                  height: double.infinity,
                  child: Center(child: Icon(CupertinoIcons.chevron_left, size: scaleSizeW(22), color: IosColors.tint(theme))),
                ),
              ),
            ),
          Expanded(
            child: Builder(builder: (context) {
              final static = onTitlePress == null;
              final row = SizedBox(
                height: double.infinity,
                child: Row(children: [
                  if (style.headerTiles && tile != null) ...[tile!, SizedBox(width: MuseloSpace.md)],
                  Flexible(
                    child: MuseloText(title, numberOfLines: 1, size: MuseloType.ptTitle2, fontWeight: MuseloType.bold, color: theme.tokens.label),
                  ),
                  if (!static || indicator != null) ...[
                    SizedBox(width: MuseloSpace.xs + 1),
                    // 标题菜单的箭头与标题同色、略小：iOS 不给它着主题色，主题色只留给选中态与主要操作
                    indicator ?? Icon(CupertinoIcons.chevron_down, size: scaleSizeW(13), color: theme.tokens.label),
                  ],
                ]),
              );
              if (static) return Semantics(header: true, label: semanticLabel, excludeSemantics: true, child: row);
              return Semantics(
                button: true,
                label: semanticLabel,
                excludeSemantics: true,
                child: MuseloTouchableOpacity(
                  activeOpacity: 0.5,
                  onPress: () {
                    onTitlePress!();
                  },
                  onLongPress: onTitleLongPress,
                  child: row,
                ),
              );
            }),
          ),
          ?trailing,
          if (actions.isNotEmpty) IosHeaderButtons(actions: actions),
        ]),
      ),
    );
  }
}

extension on IosTabHeader {
  /// 桌面版顶栏：没有页内返回（窗口标题栏的返回键与 Esc / Alt+← 统一负责），
  /// 大标题 26pt 与表格左边对齐，操作是工具栏式的方形悬停按钮而不是玻璃圆钮。
  Widget _buildDesktop(BuildContext context) {
    final theme = context.theme;
    final static = onTitlePress == null;
    final titleRow = Row(mainAxisSize: MainAxisSize.min, children: [
      if (theme.controls.headerTiles && tile != null) ...[tile!, const SizedBox(width: 12)],
      Flexible(child: MuseloText(title, numberOfLines: 1, size: MuseloType.ptDisplay, fontWeight: MuseloType.bold, color: theme.tokens.label)),
      if (!static || indicator != null) ...[
        const SizedBox(width: 6),
        indicator ?? Icon(CupertinoIcons.chevron_down, size: 14, color: theme.tokens.labelSecondary),
      ],
    ]);
    return SizedBox(
      height: IosTabHeader.height,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 20, end: 16),
        child: Row(children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: static
                  ? Semantics(header: true, label: semanticLabel, excludeSemantics: true, child: titleRow)
                  : Semantics(
                      button: true,
                      label: semanticLabel,
                      excludeSemantics: true,
                      child: MouseRegion(
                        cursor: MouseCursor.defer, // 标题是按钮（弹出菜单），用箭头指针
                        child: MuseloTouchableOpacity(activeOpacity: 0.6, onPress: onTitlePress!, onLongPress: onTitleLongPress, child: titleRow),
                      ),
                    ),
            ),
          ),
          ?trailing,
          if (actions.isNotEmpty) IosHeaderButtons(actions: actions),
        ]),
      ),
    );
  }
}

/// 顶栏按钮组：玻璃圆钮（共享一次背景拷贝）或纯主色图标，按主题 controls.headerButtons。
class IosHeaderButtons extends StatelessWidget {
  final List<IosHeaderAction> actions;
  const IosHeaderButtons({super.key, required this.actions});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    void press(IosHeaderAction a) {
      a.onPress();
    }

    if (isDesktopPlatform) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        for (final a in actions)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4),
            child: Stack(clipBehavior: Clip.none, children: [
              DesktopIconButton(label: a.label, size: 30, onTap: a.onPress, child: Icon(a.icon, size: 16, color: a.color ?? theme.tokens.labelSecondary)),
              if (a.badge != null) PositionedDirectional(top: 0, end: 0, child: IgnorePointer(child: a.badge!)),
            ]),
          ),
      ]);
    }
    Widget badged(IosHeaderAction a, Widget button) => a.badge == null
        ? button
        : Stack(clipBehavior: Clip.none, children: [
            button,
            PositionedDirectional(top: scaleSizeW(2), end: scaleSizeW(2), child: IgnorePointer(child: a.badge!)),
          ]);

    if (theme.controls.headerButtons == MuseloHeaderButtonStyle.plain) {
      final hit = scaleSizeW(MuseloSize.ptTouchTarget);
      return Row(mainAxisSize: MainAxisSize.min, children: [
        for (final a in actions)
          badged(
            a,
            Semantics(
              button: true,
              label: a.label,
              excludeSemantics: true,
              child: MuseloTouchableOpacity(
                activeOpacity: 0.4,
                onPress: () => press(a),
                child: SizedBox.square(dimension: hit, child: Center(child: Icon(a.icon, size: scaleSizeW(19), color: a.color ?? IosColors.tint(theme)))),
              ),
            ),
          ),
      ]);
    }
    return GlassLayer(
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final a in actions)
          badged(a, GlassIconButton('', iconData: a.icon, size: 34, iconSize: 14, color: a.color, shadow: false, semanticLabel: a.label, onPress: () => press(a))),
      ]),
    );
  }
}
