import 'dart:io' show Platform;

/// 当前主题的字体设置：字体族、整体文字缩放与字号阶梯（pt）。
///
/// 由主题脚本的 render 结果经 [applyTypography] 写入；MuseloType 的字号阶梯、`setSpText` 的缩放、
/// MuseloText / MuseloRichText 的默认字体族都从这里读取。
/// 刻意不依赖 widgets，pixel_ratio 这类底层文件才能引用。
class MuseloTypographyState {
  /// 平台上实际使用的字体族；null 表示系统默认。
  String? family;

  /// 主题声明的抽象字体族（system / serif / monospace / condensed / 具体字体名）。
  String familyKey = 'system';

  /// 整体文字缩放，范围 0.7–1.5。
  double scale = 1;

  final Map<String, double> sizes = Map.of(defaultTypeSizes);

  /// 字号阶梯中 [key] 的 pt 值；未知键退回默认表，再退回 15。
  double size(String key) => sizes[key] ?? defaultTypeSizes[key] ?? 15;
}

/// 主题未给出字号时的默认阶梯（pt），须与脚本运行时 muselo.typography.sizes 保持一致。
const defaultTypeSizes = <String, double>{
  'display': 34,
  'title1': 28,
  'title2': 22,
  'title3': 20,
  'heading': 18,
  'body': 17,
  'callout': 16,
  'subhead': 15,
  'text': 14,
  'label': 13,
  'caption': 12,
  'caption2': 11,
  'micro': 11,
};

/// 全局唯一的字体设置实例。
final museloTypography = MuseloTypographyState();

/// 「系统字体」在当前平台实际对应的字体族：桌面版加载随包字体后设置（见 desktop/desktop_font.dart），
/// 其他平台为 null，交给系统决定。
String? platformDefaultFamily;

/// 设置平台默认字体族；当前主题使用系统字体时立即生效。
void setPlatformDefaultFamily(String? family) {
  platformDefaultFamily = family;
  if (museloTypography.familyKey == 'system' || museloTypography.familyKey.isEmpty) museloTypography.family = family;
}

/// 把抽象字体族映射成平台字体名：Android 用系统字体别名，iOS 选中文覆盖较好的系统字体；其他值视为具体字体名原样返回。
String? resolveFontFamily(String key) {
  switch (key) {
    case '':
    case 'system':
      return platformDefaultFamily;
    case 'serif':
      return Platform.isIOS ? 'Songti SC' : 'serif';
    case 'monospace':
      return Platform.isIOS ? 'Menlo' : 'monospace';
    case 'condensed':
      return Platform.isIOS ? 'Avenir Next Condensed' : 'sans-serif-condensed';
    default:
      return key;
  }
}

/// 应用主题 render 结果里的 typography 段；字号只接受默认表里已有的键，并夹在 6–80pt。
/// 返回是否有变化（无变化时不改动状态）。
bool applyTypography(Object? value) {
  final t = value is Map ? value : const {};
  final key = (t['family'] ?? 'system').toString();
  final scale = (t['scale'] is num) ? (t['scale'] as num).toDouble().clamp(0.7, 1.5) : 1.0;
  final sizes = <String, double>{...defaultTypeSizes};
  final raw = t['sizes'];
  if (raw is Map) {
    for (final e in raw.entries) {
      final v = e.value;
      if (defaultTypeSizes.containsKey(e.key) && v is num && v.isFinite) {
        sizes[e.key.toString()] = v.toDouble().clamp(6, 80);
      }
    }
  }
  final s = museloTypography;
  final changed = s.familyKey != key || s.scale != scale || sizes.entries.any((e) => s.sizes[e.key] != e.value);
  if (!changed) return false;
  s.familyKey = key;
  s.family = resolveFontFamily(key);
  s.scale = scale;
  s.sizes
    ..clear()
    ..addAll(sizes);
  return true;
}
