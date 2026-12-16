import 'dart:async';

import '../store/setting/state.dart';
import '../store/theme/action.dart' as theme_actions;
import '../theme/themes/index.dart';
import '../utils/log.dart' as logger;
import 'common.dart';

void setShouldUseDarkColors(bool shouldUseDarkColors) {
  theme_actions.setShouldUseDarkColors(shouldUseDarkColors);
}

void applyTheme(Map<String, dynamic> theme) {
  theme_actions.setTheme(theme);
}

Future<void>? _refreshing;
bool _refreshAgain = false;

/// 按当前外观设置重新计算并应用主题；同时把生效的主题 id 写回 theme.id。
/// 连续调用会合并：进行中时只再补跑一次，保证最后一次设置生效。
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

/// 切换外观模式（light / dark / auto）。
Future<void> setAppearanceMode(String mode) {
  updateSetting({'theme.mode': mode, 'common.isAutoTheme': mode == 'auto'});
  return refreshTheme();
}

/// 为浅色或深色一侧选择主题。非自动模式下选了另一侧的主题，会顺带切到那一侧。
Future<void> selectTheme(String id, {required bool dark}) {
  final mode = appearanceMode();
  updateSetting({
    dark ? 'theme.darkId' : 'theme.lightId': id,
    if (mode != 'auto' && (mode == 'dark') != dark) ...{'theme.mode': dark ? 'dark' : 'light'},
  });
  return refreshTheme();
}

/// 旧版设置没有 theme.mode：按原来的 common.isAutoTheme 与 theme.id 推导一次并保存。
void ensureAppearanceMode() {
  final m = settingState.setting['theme.mode']?.toString() ?? '';
  if (m.isNotEmpty) return;
  updateSetting({'theme.mode': appearanceMode()});
}
