import 'package:flutter/widgets.dart';

import '../../utils/pixel_ratio.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../appearance.dart';
import '../typography.dart';

/// 字号层级（pt），实际值来自当前主题的字号阶梯。
/// 合并了两套节奏：iOS HIG（设置 / 弹层，17pt 正文）与原版紧凑列表（歌曲列表、播放器，14pt 正文）。
class MuseloType {
  MuseloType._();

  /// 页面大标题。
  static double get ptDisplay => museloTypography.size('display');

  /// 一级标题（播放详情歌名、空状态标题）。
  static double get ptTitle1 => museloTypography.size('title1');

  /// 二级标题（弹窗标题、详情页头部）。
  static double get ptTitle2 => museloTypography.size('title2');

  /// 三级标题（分区标题）。
  static double get ptTitle3 => museloTypography.size('title3');

  /// 小节标题、页面内强调标题。
  static double get ptHeading => museloTypography.size('heading');

  /// iOS 正文（设置行、弹层正文）。
  static double get ptBody => museloTypography.size('body');

  /// 强调说明、较大按钮文字。
  static double get ptCallout => museloTypography.size('callout');

  /// 次级正文。
  static double get ptSubhead => museloTypography.size('subhead');

  /// 紧凑列表正文（歌名、菜单项、按钮）。
  static double get ptText => museloTypography.size('text');

  /// 紧凑列表次级（歌手、专辑、说明）。
  static double get ptLabel => museloTypography.size('label');

  /// 说明文字、时间戳。
  static double get ptCaption => museloTypography.size('caption');

  /// 小号说明。
  static double get ptCaption2 => museloTypography.size('caption2');

  /// 徽标、角标里的极小文字。下限 11pt：主题给得更小也按 11 处理。
  static double get ptMicro {
    final v = museloTypography.size('micro');
    return v < 11 ? 11 : v;
  }

  static const FontWeight regular = FontWeight.w400;
  static const FontWeight medium = FontWeight.w500;
  static const FontWeight semibold = FontWeight.w600;
  static const FontWeight bold = FontWeight.w700;
}

/// 4pt 网格间距；`pt*` 为设计值，同名 getter 为按屏幕与主题间距密度缩放后的像素值。
///
/// iOS / 液态玻璃界面（设置、弹层、导航、播放栏）一律使用本表。
/// 从原版 1:1 移植的紧凑列表（歌曲行、排行榜、歌单网格、多选栏、菜单框）保留原版 5/10/15 节奏，
/// 刻意不改用本表，以保持与原版一致的几何。
class MuseloSpace {
  MuseloSpace._();

  static const double ptHair = 2;
  static const double ptXs = 4;
  static const double ptSm = 8;
  static const double ptMd = 12;
  static const double ptLg = 16;
  static const double ptXl = 20;
  static const double ptXxl = 24;

  /// 主题 shape.spacing 的间距密度系数。
  static double get _k => museloAppearance.spacingScale;

  static double get hair => scaleSizeW(ptHair) * _k;
  static double get xs => scaleSizeW(ptXs) * _k;
  static double get sm => scaleSizeW(ptSm) * _k;
  static double get md => scaleSizeW(ptMd) * _k;
  static double get lg => scaleSizeW(ptLg) * _k;
  static double get xl => scaleSizeW(ptXl) * _k;
  static double get xxl => scaleSizeW(ptXxl) * _k;

  /// 页面左右边距。
  static double get gutter => scaleSizeW(ptLg) * _k;
}

/// 圆角层级；getter 已乘主题圆角系数。玻璃与卡片使用超椭圆（RoundedSuperellipseBorder / LiquidRoundedSuperellipse）。
class MuseloRadius {
  MuseloRadius._();

  /// 菜单项、列表封面。
  static const double ptMd = 12;

  /// 分组列表卡片、Alert。
  static const double ptGroup = 14;

  /// 浮动玻璃面板 / sheet 顶部。
  static const double ptPanel = 24;

  /// 主题 shape.radius 的圆角系数。
  static double get _k => museloAppearance.radiusScale;

  static double get md => scaleSizeW(ptMd) * _k;
  static double get group => scaleSizeW(ptGroup) * _k;
  static double get panel => scaleSizeW(ptPanel) * _k;

  /// 把任意已按屏幕缩放的圆角（像素）再乘主题圆角系数。
  static double scaled(double v) => v * _k;
}

/// 图标尺寸层级（pt，传给 MuseloIcon(size:)）。
class MuseloIconSize {
  MuseloIconSize._();

  /// 列表行尾、输入框内图标。
  static const double sm = 15;

  /// 工具栏、玻璃按钮。
  static const double md = 17;

  /// 主要操作（播放栏控制）。
  static const double lg = 22;
}

/// 控件尺寸。
class MuseloSize {
  MuseloSize._();

  /// 最小点按目标（iOS 44pt；Android 48dp 由系统密度换算后同样满足）。
  static const double ptTouchTarget = 44;

  /// 玻璃圆形按钮直径。
  static const double ptIconButton = 40;

  /// 玻璃胶囊按钮高度。
  static const double ptPillButton = 40;

  /// 紧凑按钮高度（对话框底部按钮、列表内按钮）。
  static const double ptCompactButton = 32;

  /// 点按目标的逻辑像素。手机端下限 44：单纯 scaleSizeH(44) 会向下取整并乘用户字号，
  /// 80% 字号时只剩 35、360dp 窄屏上为 42，低于 HIG 下限，所以只允许随字号 / 大屏放大，不允许缩小。
  /// 桌面用鼠标操作，直接用换算值（按钮另有桌面专用的最小点按区）。
  static double get touchTarget {
    final scaled = scaleSizeH(ptTouchTarget);
    if (isDesktopPlatform) return scaled;
    return scaled < ptTouchTarget ? ptTouchTarget : scaled;
  }
}

/// 动效时长与曲线。时长按「移动距离 / 复杂度」分档，避免到处复制同一个数值；所有时长都乘主题 motion.scale。
class MuseloMotion {
  MuseloMotion._();

  /// 导航栏折叠、标签切换等跟手的小变化。
  static Duration get fast => _d(180);

  /// 开关、选中态、分段控件。
  static Duration get control => _d(220);

  /// 淡入淡出、列表项出现、下拉面板展开。
  static Duration get standard => _d(300);

  /// 页面转场、sheet 升起、播放详情展开。
  static Duration get emphasized => _d(420);

  /// 离场（比入场快）。
  static Duration get exit => _d(260);

  /// 选中指示器滑动（分段控件、底部导航胶囊），配 [indicatorCurve]。
  static Duration get indicator => _d(300);

  /// 入场：快起慢收。
  static const Curve standardCurve = Curves.easeOutCubic;

  /// 离场：慢起快收。
  static const Curve exitCurve = Curves.easeInCubic;

  /// 页面转场（iOS 系统曲线近似）。
  static const Curve emphasizedCurve = Cubic(0.26, 0.6, 0.2, 1);

  /// sheet 轻弹簧：末尾略有回弹但不晃。
  static const Curve springCurve = Cubic(0.18, 0.86, 0.26, 1);

  /// 指示器的轻回弹。
  static const Curve indicatorCurve = Curves.easeOutBack;

  /// 按主题 motion.scale 缩放 [ms] 毫秒；系数为 0 时得到 0（关闭动画）。
  static Duration _d(int ms) => Duration(microseconds: (ms * 1000 * museloAppearance.motionScale).round());

  /// 系统开启了「减弱动态效果」，或主题关闭了动画。
  static bool reduceMotion(BuildContext context) =>
      museloAppearance.motionScale == 0 || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  /// 减弱动态效果时返回 0，否则返回 [d]。
  static Duration of(BuildContext context, Duration d) => reduceMotion(context) ? Duration.zero : d;
}
