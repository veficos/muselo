import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/widgets.dart';

import '../../desktop/song_table.dart' show desktopTableInset;
import '../../lang/i18n.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../../store/common/hook.dart';
import '../common/button.dart';
import '../common/status_bar.dart';
import '../common/text.dart';
import '../glass/glass.dart';
import 'ios_theme.dart';
import '../../theme/tokens/tokens.dart';

/// iOS 风格的页面导航栏：标题居中、左侧可选返回按钮、右侧可选操作区，顶部自动让出状态栏高度。
///
/// 桌面平台改走 [_buildDesktop]，渲染成与其它 PC 页面一致的左对齐大标题页头。
class IosNavBar extends StatelessWidget {
  final String title;
  final VoidCallback? onBack;
  final Widget? trailing;

/// 左右两侧各预留的宽度；标题在中间区域居中，长标题不会压到两侧按钮。默认按 96pt 缩放。
  final double? sideWidth;

/// 为 true 时右侧显示活动指示器，取代 [trailing]。
  final bool busy;

  const IosNavBar({
    super.key,
    required this.title,
    this.onBack,
    this.trailing,
    this.sideWidth,
    this.busy = false,
  });

// 包一层 ChromeTextScaling：系统字号与用户字号叠加后封顶在 kChromeScaleCap，避免导航栏被放大撑破。
  @override
  Widget build(BuildContext context) => ChromeTextScaling(child: Builder(builder: _build));

  Widget _build(BuildContext context) {
    if (isDesktopPlatform) return _buildDesktop(context);
    final theme = context.theme;
    final side = sideWidth ?? scaleChromeW(96);
    return MuseloStatusBar(
      child: StatusbarHeightBuilder(
        builder: (context, statusBarHeight) => SizedBox(
          height: scaleChromeH(44) + statusBarHeight,
          child: Padding(
            padding: EdgeInsets.only(top: statusBarHeight),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: Center(
                      child: Semantics(
                        header: true,
                        child: MuseloText(
                          title,
                          size: IosType.ptHeadline * chromeFactor,
                          fontWeight: IosType.semibold,
                          color: IosColors.label(theme),
                          numberOfLines: 1,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ),
                if (onBack != null)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: side,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(start: (MuseloSpace.sm * chromeFactor)),
                        child: GlassIconButton(
                          'chevron-left',
                          shadow: false,
                          semanticLabel: i18n.t('back'),
                          onPress: onBack,
                        ),
                      ),
                    ),
                  ),
                if (busy || trailing != null)
                  Positioned(
                    right: scaleChromeW(8),
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: busy
                          ? SizedBox.square(
                              dimension: scaleChromeH(MuseloSize.ptTouchTarget),
                              child: Center(child: CupertinoActivityIndicator(radius: scaleChromeW(9), color: IosColors.secondaryLabel(theme))),
                            )
                          : trailing,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

extension on IosNavBar {
  /// PC 页头：与本地音乐、排行榜、歌单详情等桌面页面一致——大号粗体标题靠左，操作在右。
  ///
  /// 故意不画返回按钮：PC 只保留顶栏左上角那一个返回入口（另有 Alt+← / ⌘[ 与鼠标侧键），页面内不再重复。
  Widget _buildDesktop(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(desktopTableInset, 18, 12, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Semantics(
            header: true,
            child: MuseloText(title, size: MuseloType.ptDisplay, fontWeight: MuseloType.bold, color: theme.tokens.label, numberOfLines: 1),
          ),
        ),
        if (busy)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: CupertinoActivityIndicator(radius: 8, color: theme.tokens.labelSecondary),
          )
        else if (trailing != null)
          trailing!,
      ]),
    );
  }
}

/// 导航栏上的纯图标按钮（iOS bar button item）：主色图标、无底板，触控区 44pt（随框架缩放）。
class IosBarIconButton extends StatelessWidget {
  final IconData icon;
  final String semanticLabel;
  final VoidCallback onPress;
  final double size;
  const IosBarIconButton({super.key, required this.icon, required this.semanticLabel, required this.onPress, this.size = 19});

  @override
  Widget build(BuildContext context) {
    final hit = scaleChromeW(MuseloSize.ptTouchTarget);
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.4,
        onPress: () {
          onPress();
        },
        child: SizedBox.square(
          dimension: hit,
          child: Center(child: Icon(icon, size: scaleChromeW(size), color: IosColors.tint(context.theme))),
        ),
      ),
    );
  }
}

/// 导航栏上的文字按钮（iOS bar button item）：主色文字，触控区至少 44pt。
///
/// [onPress] 为 null 时显示禁用色且不可点；[destructive] 使用破坏性操作的红色。
class IosBarTextButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPress;

  /// 主要操作（保存、完成等）用 semibold 加粗。
  final bool primary;
  final bool destructive;
  const IosBarTextButton(this.label, {super.key, this.onPress, this.primary = false, this.destructive = false});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final enabled = onPress != null;
    final color = !enabled
        ? theme.tokens.labelDisabled
        : destructive
            ? IosColors.destructive(theme)
            : IosColors.tint(theme);
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.4,
        disabled: !enabled,
        onPress: () {
          onPress?.call();
        },
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: scaleChromeH(MuseloSize.ptTouchTarget), minHeight: scaleChromeH(MuseloSize.ptTouchTarget)),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: (MuseloSpace.sm * chromeFactor)),
            child: Center(
              widthFactor: 1,
              child: MuseloText(label, size: IosType.ptBody * chromeFactor, fontWeight: primary ? IosType.semibold : IosType.regular, color: color, numberOfLines: 1),
            ),
          ),
        ),
      ),
    );
  }
}
