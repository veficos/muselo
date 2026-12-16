import '../theme.dart';

final Expando<MuseloGlassStyle> _cache = Expando<MuseloGlassStyle>('MuseloGlassStyle');

/// 主题脚本 render 结果里的 `glass`（见 theme-runtime.js 的 muselo.glass），由 GlassSurface / GlassBar 读取。
/// 主题没给出时与原先的液态玻璃一致：模糊 16、标准浓度、带光泽 / 描边 / 投影。
class MuseloGlassStyle {
  /// 背景模糊半径（0 不模糊）。
  final double blur;

  /// 着色浓度调整：-1 更通透 ~ 1 完全不透明。
  final double density;

  /// 顶部光泽、渐变描边、浮动投影。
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

  /// 是否需要 BackdropFilter。
  bool get samplesBackdrop => !flat && blur > 0;

  /// 降低透明度 / 增强对比度等辅助功能开启时的不透明面板版本：
  /// 不再采样背景、不画光泽，保留描边与投影以维持层级分隔。
  MuseloGlassStyle get opaque => flat
      ? this
      : MuseloGlassStyle(blur: blur, density: density, sheen: false, stroke: stroke, shadow: shadow, flat: true);

  /// 按 [density] 调整玻璃底色的不透明度；扁平模式直接不透明。
  double alpha(double a) {
    if (flat) return 1;
    final d = density;
    final v = d >= 0 ? a + (1 - a) * d : a * (1 + d);
    return v.clamp(0.0, 1.0);
  }

  static MuseloGlassStyle of(MuseloTheme theme) => _cache[theme] ??= parse(theme.raw['glass']);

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
