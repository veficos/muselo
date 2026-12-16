/// 当前主题的形状、间距、动效与图标设置。
///
/// 由主题脚本 render 结果里的 `shape`、`motion`、`icons` 写入（见 [applyAppearance]），
/// [MuseloRadius]、[MuseloSpace]、[MuseloMotion] 与 MuseloIcon 从这里读取。
/// 与 typography 一样刻意不依赖 widgets，供底层度量文件引用。
class MuseloAppearanceState {
  /// 全局圆角系数：0 方角 ~ 2 更圆。
  double radiusScale = 1;

  /// 间距密度：0.75 紧凑 ~ 1.35 宽松。
  double spacingScale = 1;

  /// 动效时长系数：0 关闭动画。
  double motionScale = 1;

  /// default / outline / fill。
  String iconStyle = 'default';
}

final museloAppearance = MuseloAppearanceState();

double _num(Object? v, double def, double lo, double hi) => v is num && v.isFinite ? v.toDouble().clamp(lo, hi) : def;

/// 应用主题里的 shape / motion / icons；返回是否有变化。
bool applyAppearance(Map<String, dynamic> theme) {
  final shape = theme['shape'] is Map ? theme['shape'] as Map : const {};
  final motion = theme['motion'] is Map ? theme['motion'] as Map : const {};
  final icons = theme['icons'] is Map ? theme['icons'] as Map : const {};
  final a = museloAppearance;
  final radius = _num(shape['radius'], 1, 0, 2);
  final spacing = _num(shape['spacing'], 1, 0.75, 1.35);
  final scale = _num(motion['scale'], 1, 0, 2);
  final style = switch (icons['style']) {
    'outline' => 'outline',
    'fill' => 'fill',
    _ => 'default',
  };
  final changed = a.radiusScale != radius || a.spacingScale != spacing || a.motionScale != scale || a.iconStyle != style;
  a
    ..radiusScale = radius
    ..spacingScale = spacing
    ..motionScale = scale
    ..iconStyle = style;
  return changed;
}
