import 'dart:async';

import '../store/setting/state.dart';
import '../store/theme/action.dart' as theme_actions;
import '../theme/themes/index.dart';
import '../utils/log.dart' as logger;
import 'common.dart';
import 'theme_engine/registry.dart'
    show ThemeFileSync, defaultDarkThemeId, defaultLightThemeId, removeRepoThemeScripts, syncThemeRepoScripts;

// 主题的应用层：根据外观设置（浅色 / 深色 / 自动及两侧各自选择的主题）计算并应用主题，并处理主题脚本增删改后的回退。
void setShouldUseDarkColors(bool shouldUseDarkColors) {
  theme_actions.setShouldUseDarkColors(shouldUseDarkColors);
}

void applyTheme(Map<String, dynamic> theme) {
  theme_actions.setTheme(theme);
}

Future<void>? _refreshing;
bool _refreshAgain = false;

/// 按当前外观设置重新计算并应用主题，并把实际生效的主题 id 写回 `theme.id`。
/// 并发调用会合并：已有刷新进行中时只登记再跑一轮，保证最后一次设置生效；失败只记日志。
Future<void> refreshTheme() {
  if (_refreshing != null) {
    _refreshAgain = true;
    return _refreshing!;
  }
  return _refreshing = () async {
    try {
      do {
        _refreshAgain = false;
        final theme = await getTheme();
        applyTheme(theme);
        if (settingState.setting['theme.id'] != theme['id']) updateSetting({'theme.id': theme['id']});
      } while (_refreshAgain);
    } catch (e) {
      logger.log.warn('refresh theme failed: $e');
    } finally {
      _refreshing = null;
    }
  }();
}

/// 切换外观模式（`light` / `dark` / `auto`），同步旧的 `common.isAutoTheme` 设置。
Future<void> setAppearanceMode(String mode) {
  updateSetting({'theme.mode': mode, 'common.isAutoTheme': mode == 'auto'});
  return refreshTheme();
}

/// 为浅色或深色一侧指定主题。非自动模式下若选的是另一侧的主题，会顺带切到那一侧。
Future<void> selectTheme(String id, {required bool dark}) {
  final mode = appearanceMode();
  updateSetting({
    dark ? 'theme.darkId' : 'theme.lightId': id,
    if (mode != 'auto' && (mode == 'dark') != dark) ...{'theme.mode': dark ? 'dark' : 'light'},
  });
  return refreshTheme();
}

/// 兼容旧版设置：缺少 `theme.mode` 时按旧的 `common.isAutoTheme` 与 `theme.id` 推导一次并保存。
void ensureAppearanceMode() {
  final m = settingState.setting['theme.mode']?.toString() ?? '';
  if (m.isNotEmpty) return;
  updateSetting({'theme.mode': appearanceMode()});
}

// ------------------------------------------------------------------ 主题脚本变化

/// 主题脚本被删除或修改后让外观跟上：被删的主题正占用某侧时该侧回退默认主题，生效中的主题被修改则重新渲染。
Future<void> applyThemeScriptChanges({List<String> removed = const [], List<String> changed = const []}) async {
  if (removed.isEmpty && changed.isEmpty) return;
  final light = slotThemeId(false);
  final dark = slotThemeId(true);
  if (removed.contains(light)) await selectTheme(defaultLightThemeId, dark: false);
  if (removed.contains(dark)) await selectTheme(defaultDarkThemeId, dark: true);
  final active = slotThemeId(isEffectiveDark());
  if (removed.contains(light) || removed.contains(dark) || changed.contains(active)) await refreshTheme();
}

/// 源仓库同步中的 `theme/` 部分：同步脚本文件并应用变化。
Future<ThemeFileSync> syncRepoThemes(String repoId, Map<String, String> sources, Set<String> excluded) async {
  final r = await syncThemeRepoScripts(repoId, sources, excluded);
  await applyThemeScriptChanges(removed: r.removed, changed: r.changed);
  return r;
}

/// 删除源仓库时一并删除它导入的主题。
Future<void> removeRepoThemes(String repoId) async {
  final ids = await removeRepoThemeScripts(repoId);
  await applyThemeScriptChanges(removed: ids);
}
