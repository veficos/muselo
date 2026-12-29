import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../store/setting/state.dart' show settingState;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
// iOS 组件使用的设计常量门面：排版、尺寸、语义色、动效与触感。
// 数值均转发自 MuseloType / MuseloSpace / MuseloColors 等设计 token，这里只提供 iOS 命名，方便按 HIG 术语查找。

/// iOS 排版级别，对应 Human Interface Guidelines 的 Default (Large) 档。
class IosType {
  IosType._();

  /// headline 字号，已经过 setSpText 缩放。
  static double get headline => setSpText(ptHeadline);

  /// 以下为原始 pt 值，传给 MuseloText(size:) 等内部会再次调用 setSpText 的组件，避免重复缩放。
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

/// iOS 版式尺寸：以 pt 设计值定义，getter 返回已缩放的逻辑像素。
class IosMetrics {
  IosMetrics._();

  /// 收起态导航栏高度（44pt）。
  static double get navBar => scaleSizeH(44);

  /// 列表行最小高度，与 iOS 最小点按目标同为 44pt。
  static double get row => scaleSizeH(MuseloSize.ptTouchTarget);

  /// 带副标题的列表行高度（58pt）。
  static double get rowWithSubtitle => scaleSizeH(58);

  /// 分组列表的左右内缩。
  static double get groupInset => MuseloSpace.lg;

  /// 行内容的左右留白。
  static double get rowInset => MuseloSpace.lg;

  /// 分组卡片圆角。
  static double get groupRadius => MuseloRadius.group;

  /// sheet 圆角。
  static double get sheetRadius => MuseloRadius.panel;

  /// 活动指示器（菊花）半径：行内 / 导航栏用 small，整页加载用 large。
  static double get spinnerSmall => scaleSizeW(9);
  static double get spinnerLarge => scaleSizeW(11);

  /// alert 宽度（270pt）。
  static double get alertWidth => scaleSizeW(270);

  /// alert 圆角。
  static double get alertRadius => MuseloRadius.group;

  /// 最小点按目标尺寸。
  static double get touchTarget => MuseloSize.touchTarget;

  /// sheet 顶部拖动条（grabber）的宽和高。
  static double get grabberWidth => scaleSizeW(36);
  static double get grabberHeight => scaleSizeH(5);

  /// 发丝线宽度：始终为 1 个物理像素。
  static double hairline(BuildContext context) =>
      1 / MediaQuery.devicePixelRatioOf(context);
}

/// iOS 语义色。现为 [MuseloTheme] 设计 token 的别名层，保留 iOS 命名以兼容既有调用。
class IosColors {
  IosColors._();

  /// 主色调 / 可点文字，相当于 iOS 的 systemBlue。
  static Color tint(MuseloTheme theme) => theme.tokens.accent;

  /// 主要文字。
  static Color label(MuseloTheme theme) => theme.tokens.label;

  /// 次级文字（副标题、说明、尾部数值），对比度 ≥4.5:1。
  static Color secondaryLabel(MuseloTheme theme) => theme.tokens.labelSecondary;

  /// 三级文字（占位符、chevron），对比度 ≥3:1。
  static Color tertiaryLabel(MuseloTheme theme) => theme.tokens.labelTertiary;

  /// 分隔线；不透明度已包含在色值中。
  static Color separator(MuseloTheme theme) => theme.tokens.separator;

  /// 破坏性操作色，用于实底按钮或大字。
  static Color destructive(MuseloTheme theme) => theme.tokens.destructive;

  /// 破坏性 / 错误提示的小字文本色，对比度 ≥4.5:1。
  static Color destructiveText(MuseloTheme theme) => theme.tokens.destructiveText;

  /// 行按下时的高亮底色。
  static Color rowHighlight(MuseloTheme theme) => theme.tokens.highlight;

  /// sheet / alert 背后的遮罩色。
  static Color scrim(MuseloTheme theme) => theme.tokens.scrim;
}

/// iOS 动效时长与曲线。
class IosMotion {
  IosMotion._();

  /// 页面转场时长。
  static Duration get page => MuseloMotion.emphasized;

  /// sheet 弹出 / 收起时长。
  static Duration get sheet => MuseloMotion.emphasized;
  static Duration get sheetOut => MuseloMotion.exit;

  /// 页面转场曲线。
  static const Curve pageCurve = MuseloMotion.emphasizedCurve;

  /// sheet 的轻弹簧曲线：末尾略有回弹但不晃动。
  static const Curve sheetCurve = MuseloMotion.springCurve;

  static const Curve standard = MuseloMotion.standardCurve;
  static const Curve exit = MuseloMotion.exitCurve;

  /// 系统是否开启了「减弱动态效果」。
  static bool reduceMotion(BuildContext context) => MuseloMotion.reduceMotion(context);
}

/// 触觉反馈的唯一出口。iOS 的选择、冲击与通知反馈在 Android 上映射到最接近的档位。
///
/// 遵循 HIG：触感只用来确认有意义的变化，普通按钮轻点不震（系统控件也不震）。
/// 用户可在「设置 › 基本 › 触感反馈」关闭（设置项 `common.haptics`，见 [enabled]）。
/// 所有触感都应经由这里发出，不要直接调用 HapticFeedback，否则会绕过用户开关。
class IosHaptics {
  IosHaptics._();

  /// 用户是否开启了触感反馈；设置项缺失时视为开启。
  static bool get enabled => settingState.setting['common.haptics'] != false;

  /// 选择变化：分段控件、选择器、开关、选中行。
  static void selection() {
    if (enabled) HapticFeedback.selectionClick();
  }

  /// 轻量冲击：只用于确有物理感的时刻（如打开长按菜单），不要用于普通按钮轻点。
  static void light() {
    if (enabled) HapticFeedback.lightImpact();
  }

  /// 中等冲击：长按菜单弹出、full swipe 越过阈值、拖动到边界等。
  static void medium() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  /// 警示：确认执行破坏性操作（删除、清空）时使用，映射为 heavyImpact。
  static void warning() {
    if (enabled) HapticFeedback.heavyImpact();
  }
}

/// sheet 顶部的拖动条（grabber），三级文字色胶囊。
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

/// sheet 的上滑升起动画。项目的 MuseloModal 只做淡入，这里补上 iOS 式的自下而上滑入；减弱动态效果时不做动画。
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
