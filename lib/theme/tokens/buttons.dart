import 'package:flutter/widgets.dart';

import '../color_parser.dart';
import '../theme.dart';

/// 按钮形状：胶囊、圆角（半径见 [MuseloButtonStyle.radius]）、方角（固定小圆角）。
enum MuseloButtonShape { capsule, rounded, square }

/// 主要按钮的填充：主色浅底、主色实底、主色描边。
enum MuseloButtonFill { tinted, solid, outline }

/// 普通（次要）按钮的填充：玻璃、浅底、描边。
enum MuseloButtonSecondaryFill { glass, tinted, outline }

final Expando<MuseloButtonStyle> _cache = Expando<MuseloButtonStyle>('MuseloButtonStyle');

/// 主题脚本 render 结果里的 `buttons` 段（对应 theme-runtime.js 的 muselo.buttons），GlassPillButton 等按钮读取它。
/// 主题未提供时的默认值即原先的样式：胶囊、主色浅底、半粗体。
class MuseloButtonStyle {
  final MuseloButtonShape shape;

  /// [MuseloButtonShape.rounded] 的圆角（pt）。
  final double radius;
  final MuseloButtonFill fill;
  final MuseloButtonSecondaryFill secondary;

  /// 主要按钮文字字重。
  final FontWeight weight;

  /// 主题指定的主要按钮底色 / 文字色；null 表示按 [fill] 从主色派生。
  final Color? background;
  final Color? foreground;

  const MuseloButtonStyle({
    this.shape = MuseloButtonShape.capsule,
    this.radius = 10,
    this.fill = MuseloButtonFill.tinted,
    this.secondary = MuseloButtonSecondaryFill.glass,
    this.weight = FontWeight.w600,
    this.background,
    this.foreground,
  });

  /// 取主题的按钮样式，按主题实例缓存。
  static MuseloButtonStyle of(MuseloTheme theme) => _cache[theme] ??= parse(theme.raw['buttons']);

  /// 解析 `buttons` 段；未知或缺失的字段取默认值，radius 夹在 0–30pt。
  static MuseloButtonStyle parse(Object? value) {
    final m = value is Map ? value : const {};
    T pick<T extends Enum>(List<T> values, Object? v, T def) => values.where((e) => e.name == v).firstOrNull ?? def;
    Color? color(Object? v) => v is String && v.isNotEmpty ? parseColor(v) : null;
    final r = m['radius'];
    return MuseloButtonStyle(
      shape: pick(MuseloButtonShape.values, m['shape'], MuseloButtonShape.capsule),
      radius: r is num && r.isFinite ? r.toDouble().clamp(0, 30) : 10,
      fill: pick(MuseloButtonFill.values, m['fill'], MuseloButtonFill.tinted),
      secondary: pick(MuseloButtonSecondaryFill.values, m['secondary'], MuseloButtonSecondaryFill.glass),
      weight: switch (m['weight']) {
        'regular' => FontWeight.w400,
        'medium' => FontWeight.w500,
        'bold' => FontWeight.w700,
        _ => FontWeight.w600,
      },
      background: color(m['background']),
      foreground: color(m['foreground']),
    );
  }

  /// 按钮高度为 [height]（已缩放）时的实际圆角，不超过高度一半；[scaledRadius] 负责把 pt 换算成像素。
  double cornerRadius(double height, double Function(double) scaledRadius) => switch (shape) {
        MuseloButtonShape.capsule => height / 2,
        MuseloButtonShape.rounded => scaledRadius(radius).clamp(0, height / 2),
        MuseloButtonShape.square => scaledRadius(4).clamp(0, height / 2),
      };
}
