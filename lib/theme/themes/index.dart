import 'package:path/path.dart' as p;

import '../../config/legacy_values.dart';
import '../../core/common.dart' show updateSetting;
import '../../core/theme_engine/registry.dart';
import '../../store/setting/state.dart';
import '../../store/theme/state.dart';
import '../../utils/common.dart';
import '../../utils/fs.dart';
import '../../utils/log.dart' as logger;

/// 内置壁纸：主题脚本用 `asset:<名称>` 引用。
const bgImages = {
  'muselo_light.jpg': 'assets/theme_images/muselo_light.webp',
  'muselo_dark.jpg': 'assets/theme_images/muselo_dark.webp',
  'landingMoon.png': 'assets/theme_images/landingMoon.webp',
};

/// 用户为主题选择的图片保存在这里，主题脚本用 `file:<文件名>` 引用。
String get themeImageDir => '$privateStorageDirectoryPath/theme_images';

Future<void> loadThemes() => initThemeRegistry();

/// 外观模式：light / dark / auto。
String appearanceMode() {
  final m = settingState.setting['theme.mode']?.toString() ?? '';
  if (m == 'light' || m == 'dark' || m == 'auto') return m;
  if (legacyTruthy(settingState.setting['common.isAutoTheme'])) return 'auto';
  final id = settingState.setting['theme.id']?.toString() ?? '';
  return id.isNotEmpty && id == settingState.setting['theme.darkId']?.toString() ? 'dark' : 'light';
}

/// 当前应当使用深色一侧的主题。
bool isEffectiveDark() => switch (appearanceMode()) {
  'auto' => themeState.shouldUseDarkColors,
  'dark' => true,
  _ => false,
};

/// 浅色或深色一侧选中的主题 id。
String slotThemeId(bool dark) {
  final v = settingState.setting[dark ? 'theme.darkId' : 'theme.lightId']?.toString() ?? '';
  return v.isEmpty ? (dark ? defaultDarkThemeId : defaultLightThemeId) : v;
}

/// 把主题脚本的 render 结果转成界面使用的主题对象（与旧版主题 JSON 同构）。
Map<String, dynamic> themeFromRender(ThemeScript s, Map<String, dynamic> r) {
  final palette = (r['palette'] as Map).cast<String, dynamic>();
  final bg = (r['background'] as Map? ?? const {}).cast<String, dynamic>();
  final badges = (r['badges'] as Map? ?? const {}).cast<String, dynamic>();
  return {
    'id': s.id,
    'name': s.name,
    'isDark': r['dark'] == true,
    'isCustom': !s.builtin,
    'config': {
      'themeColors': {...palette, 'c-theme': r['swatch'] ?? palette['c-theme']},
      'extInfo': {
        'c-app-background': bg['app'],
        'c-main-background': bg['main'],
        'bg-image': bg['image'] ?? '',
        'bg-image-position': bg['position'] ?? 'center',
        'bg-image-size': bg['size'] ?? 'cover',
        'c-badge-primary': badges['primary'],
        'c-badge-secondary': badges['secondary'],
        'c-badge-tertiary': badges['tertiary'],
      },
    },
    'typography': r['typography'],
    'buttons': r['buttons'],
    for (final k in themeExtraSections) k: r[k],
  };
}

/// render 结果里原样交给界面的扩展段：语义色、代码配色、形状、玻璃、动效、图标、桌面歌词、控件、播放详情。
const themeExtraSections = ['colors', 'code', 'shape', 'glass', 'motion', 'icons', 'lyric', 'controls', 'player'];

/// 解析主题里的图片引用：asset:<内置壁纸>、file:<主题图片目录里的文件>、http(s) 地址。
String? resolveThemeImage(String? ref) {
  if (ref == null || ref.isEmpty) return null;
  if (ref.startsWith('asset:')) return bgImages[ref.substring(6)];
  if (ref.startsWith('file:')) {
    final name = p.basename(ref.substring(5));
    return name.isEmpty ? null : '$themeImageDir/$name';
  }
  if (isUrl(ref)) return ref;
  return null;
}

/// 计算当前应生效的主题：按外观模式取对应一侧选中的主题并渲染；失败时回退到默认主题。
Future<Map<String, dynamic>> getTheme() async {
  await initThemeRegistry();
  final dark = isEffectiveDark();
  final fallback = dark ? defaultDarkThemeId : defaultLightThemeId;
  for (final id in {slotThemeId(dark), fallback}) {
    final s = findThemeScript(id);
    final d = s == null ? null : await describeTheme(s);
    if (s == null || (d != null && !d.supports(dark))) {
      // 选中的主题已不存在（被删除的内置主题或已移除的导入主题），或者不属于这一侧
      // （旧数据把浅色主题存进了深色槽位）：这一侧改回默认主题。
      // 否则「始终深色」会把浅色主题照常渲染出来，界面看上去毫无变化。
      logger.log.warn('theme $id is ${s == null ? 'missing' : 'not a ${dark ? 'dark' : 'light'} theme'}; using $fallback');
      if (id != fallback) updateSetting({dark ? 'theme.darkId' : 'theme.lightId': fallback});
      continue;
    }
    // 先用保存的选项渲染；保存的选项让脚本出错（旧版选项、脚本升级后不兼容）时退回脚本默认选项，
    // 不然默认主题也用同一份坏选项，整次刷新失败，界面停在原来的深浅色上。
    final saved = themeOptionValues(s.id);
    for (final options in [saved, if (saved.isNotEmpty) const <String, dynamic>{}]) {
      try {
        final r = await renderTheme(s, dark: dark, options: options, persistAs: dark ? 'dark' : 'light');
        if ((r['dark'] == true) != dark) {
          logger.log.warn('theme $id rendered ${dark ? 'light' : 'dark'} colors for the ${dark ? 'dark' : 'light'} side');
          break;
        }
        return themeFromRender(s, r);
      } catch (e) {
        logger.log.warn('theme render failed: $id${identical(options, saved) ? '' : ' (default options)'}: $e');
      }
    }
  }
  throw StateError('No usable theme');
}

/// 生成界面读取的扁平主题表：色板、背景与徽标、派生色，以及字体设置。
Map<String, dynamic> buildActiveThemeColors(Map<String, dynamic> theme) {
  final config = theme['config'] as Map<String, dynamic>;
  final themeColors = config['themeColors'] as Map<String, dynamic>;
  final extInfo = Map<String, dynamic>.from(config['extInfo'] as Map<String, dynamic>);
  final isDark = theme['isDark'] == true;
  String? bgImg = resolveThemeImage(extInfo['bg-image']?.toString());
  if (isDark && legacyTruthy(settingState.setting['theme.hideBgDark'])) bgImg = null;
  return {
    'id': theme['id'],
    'name': theme['name'],
    'isDark': isDark,
    ...themeColors,
    ...extInfo,
    'c-font': themeColors['c-850'],
    'c-font-label': themeColors['c-450'],
    'c-primary-font': themeColors['c-primary'],
    'c-primary-font-hover': themeColors['c-primary-alpha-300'],
    'c-primary-font-active': themeColors['c-primary-dark-100-alpha-200'],
    'c-primary-background': themeColors['c-primary-light-400-alpha-700'],
    'c-primary-background-hover': themeColors['c-primary-light-300-alpha-800'],
    'c-primary-background-active': themeColors['c-primary-light-100-alpha-800'],
    'c-primary-input-background': themeColors['c-primary-light-400-alpha-700'],
    'c-button-font': themeColors['c-primary-alpha-100'],
    'c-button-font-selected': themeColors['c-primary-dark-100-alpha-100'],
    'c-button-background': themeColors['c-primary-light-400-alpha-700'],
    'c-button-background-selected': themeColors['c-primary-alpha-600'],
    'c-button-background-hover': themeColors['c-primary-light-300-alpha-600'],
    'c-button-background-active': themeColors['c-primary-light-100-alpha-600'],
    'c-list-header-border-bottom': themeColors['c-primary-alpha-900'],
    'c-content-background': themeColors['c-primary-light-1000'],
    'c-border-background': themeColors['c-primary-light-100-alpha-700'],
    'bg-image': bgImg,
    'typography': theme['typography'],
    'buttons': theme['buttons'],
    for (final k in themeExtraSections) k: theme[k],
  };
}
