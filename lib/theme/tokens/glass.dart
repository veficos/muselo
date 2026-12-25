import '../theme.dart';

final Expando<MuseloGlassStyle> _cache = Expando<MuseloGlassStyle>('MuseloGlassStyle');

/// 主题脚本 render 结果里的 `glass` 段（对应 theme-runtime.js 的 muselo.glass），GlassSurface / GlassBar 读取它。
/// 主题未提供时即原先的液态玻璃：模糊 16、标准浓度、带光泽 / 描边 / 投影。
class MuseloGlassStyle {
  /// 背景模糊半径（0 不模糊）。
  final double blur;

  /// 着色浓度调整：-1 更通透 ~ 1 完全不透明。
  final double density;

  /// 是否绘制顶部光泽、渐变描边、浮动投影。
  final bool sheen;
  final bool stroke;
  final bool shadow;

  /// 扁平模式：不采样背景，玻璃改为不透明面板。
  final bool flat;

  const MuseloGlassStyle({
    this.blur = 16,
    this.density = 0,
    this.sheen = true,
    this.stroke = true,
    this.shadow = true,
    this.flat = false,
  });

  /// 是否需要 BackdropFilter 采样背景。
  bool get samplesBackdrop => !flat && blur > 0;

  /// 辅助功能（降低透明度 / 增强对比度）开启时使用的不透明版本：
  /// 不采样背景、不画光泽，保留描边与投影来维持层级分隔。
  MuseloGlassStyle get opaque => flat
      ? this
      : MuseloGlassStyle(blur: blur, density: density, sheen: false, stroke: stroke, shadow: shadow, flat: true);

  /// 按 [density] 调整玻璃底色的不透明度 [a]：正值向 1 靠拢，负值按比例变淡；扁平模式恒为 1。
  double alpha(double a) {
    if (flat) return 1;
    final d = density;
    final v = d >= 0 ? a + (1 - a) * d : a * (1 + d);
    return v.clamp(0.0, 1.0);
  }

  /// 取主题的玻璃样式，按主题实例缓存。
  static MuseloGlassStyle of(MuseloTheme theme) => _cache[theme] ??= parse(theme.raw['glass']);

  /// 解析 `glass` 段；数值夹到合法范围，布尔项除 flat 外默认开启。
  static MuseloGlassStyle parse(Object? raw) {
    if (raw is! Map) return const MuseloGlassStyle();
    double n(Object? v, double def, double lo, double hi) => v is num && v.isFinite ? v.toDouble().clamp(lo, hi) : def;
    return MuseloGlassStyle(
      blur: n(raw['blur'], 16, 0, 40),
      density: n(raw['density'], 0, -1, 1),
      sheen: raw['sheen'] != false,
      stroke: raw['stroke'] != false,
      shadow: raw['shadow'] != false,
      flat: raw['flat'] == true,
    );
  }
}
