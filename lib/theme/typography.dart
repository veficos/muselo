import 'dart:io' show Platform;

/// 当前主题的字体设置：字体族、整体文字缩放与字号阶梯（pt）。
///
/// 由主题脚本的 render 结果写入（见 `applyTypography`），[MuseloType] 的字号阶梯、
/// `setSpText` 的缩放与 MuseloText / MuseloRichText 的默认字体族都从这里读取。
/// 刻意不依赖 widgets，供 pixel_ratio 这类底层文件引用。
class MuseloTypographyState {
  /// 平台上实际使用的字体族；null 表示系统默认。
  String? family;

  /// 主题声明的抽象字体族（system / serif / monospace / condensed / 具体字体名）。
  String familyKey = 'system';

  double scale = 1;

  final Map<String, double> sizes = Map.of(defaultTypeSizes);

  double size(String key) => sizes[key] ?? defaultTypeSizes[key] ?? 15;
}

/// 主题未给出字号时的默认阶梯，与运行时 muselo.typography.sizes 一致。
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

final museloTypography = MuseloTypographyState();

/// 「系统字体」在当前平台实际对应的字体族：桌面版加载随包字体后设为它（见 desktop/desktop_font.dart），
/// 其余平台为 null（交给系统）。
String? platformDefaultFamily;

/// 设置平台默认字体族；当前主题用的是系统字体时立即生效。
void setPlatformDefaultFamily(String? family) {
  platformDefaultFamily = family;
  if (museloTypography.familyKey == 'system' || museloTypography.familyKey.isEmpty) museloTypography.family = family;
}

/// 抽象字体族到平台字体名：安卓走系统字体别名，iOS 选中文覆盖较好的系统字体。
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

/// 应用主题 render 结果里的 typography；返回是否有变化。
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
