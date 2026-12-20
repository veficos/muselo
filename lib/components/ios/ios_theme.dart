import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../store/setting/state.dart' show settingState;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';

/// iOS 排版级别（pt）。数值取自 Human Interface Guidelines 的 Default (Large) 档。
class IosType {
  IosType._();

  static double get headline => setSpText(ptHeadline);

  /// 原始 pt 值，传给 MuseloText(size:) 这类自己会再调用 setSpText 的组件。
  static double get ptLargeTitle => MuseloType.ptDisplay;
  static double get ptTitle1 => MuseloType.ptTitle1;
  static double get ptTitle2 => MuseloType.ptTitle2;
  static double get ptTitle3 => MuseloType.ptTitle3;
  static double get ptHeadline => MuseloType.ptBody;
  static double get ptBody => MuseloType.ptBody;
  static double get ptCallout => MuseloType.ptCallout;
  static double get ptSubhead => MuseloType.ptSubhead;
  static double get ptFootnote => MuseloType.ptLabel;
  static double get ptCaption1 => MuseloType.ptCaption;
  static double get ptCaption2 => MuseloType.ptCaption2;

  static const FontWeight regular = MuseloType.regular;
  static const FontWeight medium = MuseloType.medium;
  static const FontWeight semibold = MuseloType.semibold;
  static const FontWeight bold = MuseloType.bold;
}

/// iOS 版式尺寸：按 pt 设计值，getter 返回已缩放的逻辑像素。
class IosMetrics {
  IosMetrics._();

  /// 收起态导航栏高度。
  static double get navBar => scaleSizeH(44);

  /// 列表行最小高度；iOS 的最小点按目标也是 44。
  static double get row => scaleSizeH(MuseloSize.ptTouchTarget);

  /// 带副标题的行。
  static double get rowWithSubtitle => scaleSizeH(58);

  /// 分组列表左右内缩。
  static double get groupInset => MuseloSpace.lg;

  /// 行内左右留白。
  static double get rowInset => MuseloSpace.lg;

  /// 分组卡片圆角。
  static double get groupRadius => MuseloRadius.group;

  /// sheet 圆角。
  static double get sheetRadius => MuseloRadius.panel;

  /// 活动指示器（菊花）半径：行内 / 导航栏用 small，整页加载用 large
  static double get spinnerSmall => scaleSizeW(9);
  static double get spinnerLarge => scaleSizeW(11);

  /// alert 宽度。
  static double get alertWidth => scaleSizeW(270);

  /// alert 圆角。
  static double get alertRadius => MuseloRadius.group;

  /// 最小点按目标。
  static double get touchTarget => MuseloSize.touchTarget;

  /// sheet 顶部的拖动条。
  static double get grabberWidth => scaleSizeW(36);
  static double get grabberHeight => scaleSizeH(5);

  /// 发丝线：始终 1 物理像素。
  static double hairline(BuildContext context) =>
      1 / MediaQuery.devicePixelRatioOf(context);
}

/// iOS 语义色。现在是 [MuseloColors] 的别名层，保留旧名以兼容既有调用。
class IosColors {
  IosColors._();

  /// 主色调 / 可点文字（iOS 的 systemBlue 位置）。
  static Color tint(MuseloTheme theme) => theme.tokens.accent;

  /// 主文字。
  static Color label(MuseloTheme theme) => theme.tokens.label;

  /// 次级文字（副标题、说明、尾部数值），对比度 ≥4.5:1。
  static Color secondaryLabel(MuseloTheme theme) => theme.tokens.labelSecondary;

  /// 三级文字（占位符、chevron），对比度 ≥3:1。
  static Color tertiaryLabel(MuseloTheme theme) => theme.tokens.labelTertiary;

  /// 分隔线（不透明度已含在色值里）。
  static Color separator(MuseloTheme theme) => theme.tokens.separator;

  /// 破坏性操作（实底 / 大字）。
  static Color destructive(MuseloTheme theme) => theme.tokens.destructive;

  /// 破坏性 / 错误的小字文本，对比度 ≥4.5:1。
  static Color destructiveText(MuseloTheme theme) => theme.tokens.destructiveText;

  /// 行按下时的高亮。
  static Color rowHighlight(MuseloTheme theme) => theme.tokens.highlight;

  /// 遮罩（sheet / alert 背后）。
  static Color scrim(MuseloTheme theme) => theme.tokens.scrim;
}

/// iOS 动效节奏。
class IosMotion {
  IosMotion._();

  /// 页面转场。
  static Duration get page => MuseloMotion.emphasized;

  /// sheet 弹出 / 收起。
  static Duration get sheet => MuseloMotion.emphasized;
  static Duration get sheetOut => MuseloMotion.exit;

  /// iOS 的页面转场曲线。
  static const Curve pageCurve = MuseloMotion.emphasizedCurve;

  /// sheet 的轻弹簧：末尾略有回弹，但不会晃。
  static const Curve sheetCurve = MuseloMotion.springCurve;

  static const Curve standard = MuseloMotion.standardCurve;
  static const Curve exit = MuseloMotion.exitCurve;

  /// 是否开启了「减弱动态效果」。
  static bool reduceMotion(BuildContext context) => MuseloMotion.reduceMotion(context);
}

/// 触觉反馈。iOS 的选择、轻点与通知反馈在 Android 上映射到最接近的档位。
///
/// HIG：触感只用来确认有意义的变化，普通按钮轻点不要震（系统控件也不震），
/// 且用户可以在「设置 › 基本 › 触感反馈」关闭（[enabled]，设置项 `common.haptics`）。
/// 所有触感都应经由这里发出，不要直接调用 HapticFeedback。
class IosHaptics {
  IosHaptics._();

  /// 用户是否开启了触感反馈（默认开启）。
  static bool get enabled => settingState.setting['common.haptics'] != false;

  /// 选择变化（分段控件、选择器、开关、选中行）。
  static void selection() {
    if (enabled) HapticFeedback.selectionClick();
  }

  /// 轻量冲击：只用于确有物理感的时刻（如打开长按菜单），不要用在普通按钮轻点上。
  static void light() {
    if (enabled) HapticFeedback.lightImpact();
  }

  /// 中等（长按菜单弹出、sheet 吸附到档位、拖动到边界）。
  static void medium() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  /// 警示：确认执行破坏性操作（删除、清空）时。
  static void warning() {
    if (enabled) HapticFeedback.heavyImpact();
  }
}

/// sheet 顶部的拖动条（grabber）。
class IosGrabber extends StatelessWidget {
  const IosGrabber({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: EdgeInsets.only(top: scaleSizeH(6), bottom: scaleSizeH(2)),
      child: Center(
        child: SizedBox(
          width: IosMetrics.grabberWidth,
          height: IosMetrics.grabberHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: IosColors.tertiaryLabel(theme),
              borderRadius: BorderRadius.circular(IosMetrics.grabberHeight / 2),
            ),
          ),
        ),
      ),
    );
  }
}

/// sheet 升起动画。项目的 MuseloModal 只做淡入，这里补上 iOS 的上滑。
class IosSheetRise extends StatefulWidget {
  final Widget child;
  const IosSheetRise({super.key, required this.child});
  @override
  State<IosSheetRise> createState() => _IosSheetRiseState();
}

class _IosSheetRiseState extends State<IosSheetRise>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: IosMotion.sheet,
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MuseloMotion.reduceMotion(context)
      ? widget.child
      : SlideTransition(
    position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
        .animate(CurvedAnimation(parent: _c, curve: IosMotion.sheetCurve)),
    child: widget.child,
  );
}
