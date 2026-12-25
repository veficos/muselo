import '../theme.dart';

final Expando<MuseloControlStyle> _cache = Expando<MuseloControlStyle>('MuseloControlStyle');

/// 筛选标签（分类、平台、来源）的选中样式：主色淡底、主色实底、主色描边。
enum MuseloChipStyle { tinted, solid, outline }

/// 页面顶栏右侧按钮：玻璃圆钮，或 iOS 栏按钮式的纯主色图标。
enum MuseloHeaderButtonStyle { glass, plain }

/// 播放详情进度条：iOS 细条（拖动时变粗、无圆点）或经典带圆点样式。
enum MuseloProgressStyle { ios, classic }

/// 主题脚本 render 结果里的 `controls` 与 `player` 段（对应 theme-runtime.js 的 muselo.controls / muselo.player），
/// IosChip、IosTabHeader、播放详情等读取它。主题未提供时为 iOS 默认：淡底标签、玻璃圆钮、
/// 不显示列表图标块、iOS 细进度条、非当前歌词 60% 不透明。
class MuseloControlStyle {
  final MuseloChipStyle chip;
  final MuseloHeaderButtonStyle headerButtons;

  /// 「我的列表」「排行榜」标题前是否显示彩色图标块。
  final bool headerTiles;
  final MuseloProgressStyle progress;

  /// 非当前歌词行的不透明度（0.2～1）。
  final double lyricDim;

  const MuseloControlStyle({
    this.chip = MuseloChipStyle.tinted,
    this.headerButtons = MuseloHeaderButtonStyle.glass,
    this.headerTiles = false,
    this.progress = MuseloProgressStyle.ios,
    this.lyricDim = 0.6,
  });

  /// 取主题的控件样式，按主题实例缓存。
  static MuseloControlStyle of(MuseloTheme theme) => _cache[theme] ??= parse(theme.raw['controls'], theme.raw['player']);

  /// 解析 `controls` / `player` 段；未知值取默认，lyricDim 夹在 0.2–1。
  static MuseloControlStyle parse(Object? controls, Object? player) {
    final c = controls is Map ? controls : const {};
    final p = player is Map ? player : const {};
    T pick<T extends Enum>(List<T> values, Object? v, T def) => values.firstWhere((e) => e.name == v, orElse: () => def);
    final dim = p['lyricDim'];
    return MuseloControlStyle(
      chip: pick(MuseloChipStyle.values, c['chip'], MuseloChipStyle.tinted),
      headerButtons: pick(MuseloHeaderButtonStyle.values, c['headerButtons'], MuseloHeaderButtonStyle.glass),
      headerTiles: c['headerTiles'] == true,
      progress: pick(MuseloProgressStyle.values, p['progress'], MuseloProgressStyle.ios),
      lyricDim: dim is num && dim.isFinite ? dim.toDouble().clamp(0.2, 1.0) : 0.6,
    );
  }
}
