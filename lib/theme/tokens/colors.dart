import 'dart:math' as math;
import 'dart:ui';

import '../color_parser.dart';
import '../theme.dart';

/// 正文与次级文字最低对比度（WCAG AA）。
const double kTextContrast = 4.5;

/// 图标、控件边界、占位符等非文本元素最低对比度。
const double kNonTextContrast = 3.0;

final Expando<MuseloColors> _cache = Expando<MuseloColors>('MuseloColors');

/// 界面使用的语义色，由当前扁平主题表推导，并对文字类颜色做 WCAG 对比度兜底。
/// 主题脚本的 `colors` 段可覆盖大部分键，未覆盖的按默认规则推导。
class MuseloColors {
  /// 当前主题是否为深色。
  final bool isDark;

  /// 主色：可点文字、选中态、进度、开关轨道（iOS systemBlue 的位置），对比度 ≥4.5:1。
  final Color accent;

  /// 主色实底（播放按钮、主操作按钮的填充），取主题原始 c-primary。
  final Color accentSolid;

  /// 放在 [accentSolid] 上的前景：白或深色中对比度更高的一个。
  final Color onAccent;

  /// 主色实底按钮的柔和投影。
  final Color accentGlow;

  /// 玻璃内的选中色块、指示器底色。
  final Color accentWash;

  /// 主色浅底：标签、徽标、次要按钮背景。
  final Color accentContainer;

  /// 主文字。
  final Color label;

  /// 次级文字（副标题、说明、尾部数值），保证 ≥4.5:1。
  final Color labelSecondary;

  /// 三级文字（占位符、chevron、禁用说明），保证 ≥3:1。
  final Color labelTertiary;

  /// 禁用态前景。
  final Color labelDisabled;

  /// 主题的不透明内容底色（对比度计算的参考面）。
  final Color background;

  /// 滚动内容里的磨砂卡片填充。保留为主题脚本色键，当前界面没有读取。
  final Color surface;

  /// 磨砂卡片描边。保留为主题脚本色键，当前界面没有读取。
  final Color surfaceStroke;

  /// 输入框、搜索框等可填写区域的填充。
  final Color fill;

  /// 开关、滑块等控件的未激活轨道（iOS systemFill）。
  final Color controlTrack;

  /// 行 / 按钮按下高亮。
  final Color highlight;

  /// 发丝分隔线。
  final Color separator;

  /// 主题描边（输入框、封面占位、分区下边线），随主题色调。
  final Color border;

  /// 输入框 / 文本域底色（带主题色调）。
  final Color inputFill;

  /// 列表 / 导航中当前选中项的背景。
  final Color selectedBackground;

  /// 破坏性操作的实底 / 大字（删除按钮、警示动作、状态点与填充图标）。只保证 ≥3:1。
  final Color destructive;

  /// 破坏性 / 错误的小字文本（错误横幅、状态说明等 17pt 以下常规字重）：
  /// 保证 ≥4.5:1。实底红在浅色背景上只有 ~3.5:1，达不到正文对比度，故文本单独成色。
  final Color destructiveText;
  /// 成功 / 警告状态色。
  final Color success;
  final Color warning;

  /// 弹层背后的遮罩。
  final Color scrim;

  /// 抽屉背后的遮罩（略重，侧滑时仍能分清层级）。保留为主题脚本色键，当前界面没有读取。
  final Color drawerScrim;

  /// 浮动玻璃的外投影色。
  final Color shadow;

  /// 液态玻璃的材质底色（appearance tint，alpha 为与背景的混合强度）：取主题的应用底色，
  /// 有色主题再带一点主色，让导航胶囊、按钮、弹窗等玻璃跟随主题变色；白色主题保持纯白玻璃。
  final Color glassTint;

  /// 玻璃里的选中色块（导航胶囊指示器、分段控件滑块）。白色等中性底主题用中性灰，
  /// 有色主题用主色淡色。
  final Color glassSelection;

  /// 封面等大图的投影色。
  final Color artworkShadow;

  /// 玻璃 / 按钮按下时叠加的高亮。
  final Color pressHighlight;

  /// 面板、弹窗（sheet）背后的遮罩：中性黑，深色模式更重。
  final Color sheetScrim;

  /// 封面上压文字 / 图标时的暗化层与其前景。
  final Color artworkScrim;
  final Color onArtwork;

  /// 搜索框、设置输入框的填充（iOS tertiarySystemFill）。
  final Color searchField;

  /// 网盘 / 网络存储 / 媒体服务器品牌图标砖的底色（浅色默认白，让透明底的品牌 logo 可读）。
  final Color providerTile;

  /// 品牌图标砖统一的发丝描边，使白底 logo 与自带底色的图标读成同一族。
  final Color providerTileBorder;

  /// 收藏 / 「我的收藏」红心。
  final Color favorite;

  /// 「我的列表」默认列表、收藏、稍后播放的图标底色。
  final Color listDefault;
  final Color listLove;
  final Color listTemp;

  /// 排行榜图标底色。
  final Color chart;

  /// 播放详情歌词：当前行与其余行。
  final Color lyricActive;
  final Color lyricInactive;

  /// 文字 / 图标阴影（设置里开启「字体阴影」时使用）。
  final Color textShadow;

  /// Toast（iOS HUD）的实底与前景；主题 colors 段里对应的键为 `toast` / `onToast`。
  final Color toastBackground;
  final Color onToast;

  /// 主题自带的徽标三色（音质、来源等），已做对比度兜底。
  final Color badgePrimary;
  final Color badgeSecondary;
  final Color badgeTertiary;

  const MuseloColors._({
    required this.isDark,
    required this.accent,
    required this.accentSolid,
    required this.onAccent,
    required this.accentGlow,
    required this.accentWash,
    required this.accentContainer,
    required this.label,
    required this.labelSecondary,
    required this.labelTertiary,
    required this.labelDisabled,
    required this.background,
    required this.surface,
    required this.surfaceStroke,
    required this.fill,
    required this.controlTrack,
    required this.highlight,
    required this.separator,
    required this.border,
    required this.inputFill,
    required this.selectedBackground,
    required this.destructive,
    required this.destructiveText,
    required this.success,
    required this.warning,
    required this.scrim,
    required this.drawerScrim,
    required this.shadow,
    required this.glassTint,
    required this.glassSelection,
    required this.artworkShadow,
    required this.pressHighlight,
    required this.sheetScrim,
    required this.artworkScrim,
    required this.onArtwork,
    required this.searchField,
    required this.providerTile,
    required this.providerTileBorder,
    required this.favorite,
    required this.listDefault,
    required this.listLove,
    required this.listTemp,
    required this.chart,
    required this.lyricActive,
    required this.lyricInactive,
    required this.textShadow,
    required this.toastBackground,
    required this.onToast,
    required this.badgePrimary,
    required this.badgeSecondary,
    required this.badgeTertiary,
  });

  static const Color transparent = Color(0x00000000);

  /// 取 [theme] 的语义色，按主题实例缓存。
  static MuseloColors of(MuseloTheme theme) => _cache[theme] ??= _build(theme);

  static MuseloColors _build(MuseloTheme t) {
    final dark = t.isDark;
    var background = _opaque(t.color('c-content-background'));
    if (t.color('c-content-background').a == 0) {
      background = dark ? const Color(0xFF18152C) : const Color(0xFFFFFFFF);
    }
    // 浅色主题没有壁纸时，页面底色就是不透明的 c-main-background（主色淡染的纯色）：
    // 对比度以它为参考，弹窗、播放栏等实底面板也与页面同色。
    final main = t.color('c-main-background');
    if (!dark && (t.bgImage ?? '').isEmpty && main.a >= 0.99) background = _opaque(main);
    final label = _ensureContrast(t.color('c-font'), t.color('c-font'), background, kTextContrast);
    final accentRaw = t.color('c-primary-font');
    final accent = _readableAccent(t, accentRaw, label, background);
    final solidRaw = t.color('c-primary');
    final solid = solidRaw.a == 0 ? accent : _opaque(solidRaw);
    Color nonEmpty(Color c, Color fallback) => c.a == 0 ? fallback : c;

    Color badge(String key, Color fallback) {
      final c = t.color(key);
      return _ensureContrast(c.a == 0 ? fallback : c, label, background, kTextContrast);
    }

    final appBg = t.color('c-app-background');
    final glassBase = dark || appBg.a == 0 ? background : _over(appBg, const Color(0xFFFFFFFF));
    final neutralBase = !dark && glassBase.computeLuminance() > 0.97;
    // 主题脚本 colors 段的覆盖值；空值或缺失时用默认推导。
    final overrides = t.raw['colors'];
    Color o(String key, Color def) {
      if (overrides is! Map) return def;
      final v = overrides[key];
      if (v == null || v == '') return def;
      final c = parseColor(v.toString(), def);
      return c;
    }

    final glassTint = _mix(glassBase, solid, neutralBase ? 0 : (dark ? 0.16 : 0.10)).withValues(alpha: dark ? 0.42 : 0.40);

    // 实底红只保证 ≥3:1（够大字 / 填充用），文本红在同一背景上再拉到 ≥4.5:1；两者都可被主题覆盖。
    final destructive = o('destructive', dark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30));
    final destructiveText = o('destructiveText', _ensureContrast(destructive, label, background, kTextContrast));

    return MuseloColors._(
      isDark: dark,
      accent: accent,
      accentSolid: solid,
      onAccent: contrast(const Color(0xFFFFFFFF), solid) >= contrast(const Color(0xFF15122A), solid)
          ? const Color(0xFFFFFFFF)
          : const Color(0xFF15122A),
      accentGlow: t.color('c-primary-alpha-500'),
      accentWash: t.color(dark ? 'c-primary-alpha-700' : 'c-primary-alpha-800'),
      accentContainer: nonEmpty(t.color('c-button-background'), t.color('c-primary-alpha-800')),
      label: label,
      labelSecondary: _ensureContrast(t.color('c-font-label'), label, background, kTextContrast),
      labelTertiary: o('labelTertiary', _ensureContrast(
        dark ? const Color(0x99EBEBF5) : const Color(0x993C3C43),
        label,
        background,
        kNonTextContrast,
      )),
      labelDisabled: o('labelDisabled', dark ? const Color(0x4DEBEBF5) : const Color(0x4D3C3C43)),
      background: background,
      surface: o('surface', dark ? const Color(0x24FFFFFF) : const Color(0x9EFFFFFF)),
      surfaceStroke: o('surfaceStroke', dark ? const Color(0x1FFFFFFF) : const Color(0xB3FFFFFF)),
      fill: o('fill', dark ? const Color(0x1FFFFFFF) : const Color(0x0F000000)),
      controlTrack: o('controlTrack', dark ? const Color(0x4DEBEBF5) : const Color(0x33787880)),
      highlight: o('highlight', dark ? const Color(0x1FFFFFFF) : const Color(0x14000000)),
      separator: o('separator', dark ? const Color(0x5454545C) : const Color(0x4A3C3C43)),
      border: nonEmpty(t.color('c-border-background'), dark ? const Color(0x3DFFFFFF) : const Color(0x293C3C43)),
      inputFill: nonEmpty(t.color('c-primary-input-background'), dark ? const Color(0x1FFFFFFF) : const Color(0x0F000000)),
      selectedBackground: nonEmpty(t.color('c-primary-background-active'), t.color('c-primary-alpha-800')),
      destructive: destructive,
      destructiveText: destructiveText,
      success: o('success', dark ? const Color(0xFF30D158) : const Color(0xFF248A3D)),
      warning: o('warning', dark ? const Color(0xFFFFD60A) : const Color(0xFFB25000)),
      scrim: o('scrim', dark ? const Color(0x8C000000) : const Color(0x59000000)),
      drawerScrim: o('drawerScrim', const Color(0x99000000)),
      shadow: o('shadow', dark ? const Color(0x66000000) : (neutralBase ? const Color(0x1F000000) : const Color(0x262A1A6E))),
      glassTint: o('glassTint', glassTint),
      glassSelection: neutralBase ? const Color(0x14000000) : t.color(dark ? 'c-primary-alpha-700' : 'c-primary-alpha-800'),
      artworkShadow: o('artworkShadow', dark ? const Color(0x66000000) : (neutralBase ? const Color(0x33000000) : const Color(0x40221548))),
      pressHighlight: o('pressHighlight', dark ? const Color(0x29FFFFFF) : const Color(0x17000000)),
      // 中性黑；深色模式需要更重才能把 sheet 与页面分开。
      sheetScrim: o('sheetScrim', dark ? const Color(0x66000000) : const Color(0x33000000)),
      artworkScrim: o('artworkScrim', const Color(0x73000000)),
      onArtwork: o('onArtwork', const Color(0xFFFFFFFF)),
      searchField: o('searchField', dark ? const Color(0x3D767680) : const Color(0x1F767680)),
      providerTile: o('providerTile', const Color(0xFFFFFFFF)),
      providerTileBorder: o('providerTileBorder', const Color(0x1F000000)),
      favorite: o('favorite', const Color(0xFFFF2D55)),
      listDefault: o('listDefault', const Color(0xFF007AFF)),
      listLove: o('listLove', const Color(0xFFFF2D55)),
      listTemp: o('listTemp', const Color(0xFFFF9500)),
      chart: o('chart', const Color(0xFFFF3B30)),
      lyricActive: o('lyricActive', nonEmpty(t.color('c-primary'), accent)),
      lyricInactive: o('lyricInactive', nonEmpty(t.color('c-350'), label.withValues(alpha: 0.6))),
      textShadow: o('textShadow', nonEmpty(t.color('c-primary-dark-300-alpha-800'), const Color(0x33000000))),
      // 浅色模式深底白字；深色模式用抬高一级的灰底，避免融进黑色背景。
      toastBackground: o('toast', dark ? const Color(0xF248484A) : const Color(0xEE2C2A33)),
      onToast: o('onToast', const Color(0xFFFFFFFF)),
      badgePrimary: badge('c-badge-primary', accent),
      badgeSecondary: badge('c-badge-secondary', const Color(0xFF3B6CF0)),
      badgeTertiary: badge('c-badge-tertiary', const Color(0xFFE7AA36)),
    );
  }

  /// [fg] 相对 [bg] 的 WCAG 2.x 对比度；半透明颜色先合成（底色合成到白色上，前景合成到底色上）。
  static double contrast(Color fg, Color bg) {
    final b = _opaque(bg);
    final f = _over(fg, b);
    final l1 = f.computeLuminance();
    final l2 = b.computeLuminance();
    return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
  }

  static Color _opaque(Color c) => c.a >= 1 ? c : _over(c, const Color(0xFFFFFFFF));

  static Color _over(Color fg, Color bg) {
    final a = fg.a;
    if (a >= 1) return fg;
    return Color.from(
      alpha: 1,
      red: fg.r * a + bg.r * (1 - a),
      green: fg.g * a + bg.g * (1 - a),
      blue: fg.b * a + bg.b * (1 - a),
    );
  }

  static Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

  /// 文字用的主色：原色已达 4.5:1 时原样返回；否则沿主题自己的色阶找第一个达标的（亮底往深、暗底往浅），
  /// 保持色相与饱和度——直接混向正文灰会把橙、粉之类的主色变成发灰的土色。色阶都不达标才退回混色。
  static Color _readableAccent(MuseloTheme t, Color raw, Color label, Color bg) {
    if (contrast(raw, bg) >= kTextContrast) return raw;
    final dir = bg.computeLuminance() > 0.4 ? 'dark' : 'light';
    for (final step in const [100, 200, 300, 400, 500, 600, 700, 800, 900]) {
      final c = t.color('c-primary-$dir-$step');
      if (c.a < 1) continue;
      if (contrast(c, bg) >= kTextContrast) return c;
    }
    return _ensureContrast(raw, label, bg, kTextContrast);
  }

  /// 对比度不足时把 [c] 分 20 步混向 [toward]（通常是主文字色），直到达到 [ratio]；[toward] 本身不达标时改混向纯黑或纯白。
  /// 已达标的颜色原样返回，尊重主题作者的选择。
  static Color _ensureContrast(Color c, Color toward, Color bg, double ratio) {
    if (contrast(c, bg) >= ratio) return c;
    final opaqueStart = _over(c, bg);
    final target = contrast(toward, bg) >= ratio
        ? _over(toward, bg)
        : (bg.computeLuminance() > 0.4 ? const Color(0xFF000000) : const Color(0xFFFFFFFF));
    for (var i = 1; i <= 20; i++) {
      final m = _mix(opaqueStart, target, i / 20);
      if (contrast(m, bg) >= ratio) return m;
    }
    return target;
  }
}
