import 'package:flutter/widgets.dart';

import '../../components/ios/ios_alert.dart';
import '../../core/theme.dart' as core_theme;
import '../../core/theme_engine/registry.dart';
import '../../lang/i18n.dart';
import '../../theme/themes/index.dart';
import '../../utils/log.dart';
import '../../utils/tools.dart';

/// 检查导入主题的来源是否有新版本，有则更新；结果用提示告知（主题设置页用）。
Future<void> checkThemeUpdate(BuildContext context, ThemeScript s) async {
  toast(i18n.t('theme_update_checking'));
  try {
    final next = await updateThemeFromSource(s.id);
    if (next == null) {
      toast(i18n.t('theme_update_latest'));
      return;
    }
    toast(i18n.t('theme_update_done', {'name': next.name}));
    if (slotThemeId(isEffectiveDark()) == next.id) await core_theme.refreshTheme();
  } catch (e) {
    // 检查更新是用户点的操作：失败用警告框说明并可重试；原始错误（HTTP 状态、脚本报错）只写日志
    log.error('theme update (${s.id}) failed: $e');
    await showFailureAlert(i18n.t('theme_update_failed'), message: themeErrorReason(e, update: true), onRetry: () => checkThemeUpdate(context, s));
  }
}

/// 导入 / 更新主题失败时给用户看的原因：注册表自己抛出的本地化说明（脚本为空、超过大小、缺少 @name 等）
/// 可以直接展示；HTTP 状态码、脚本运行报错等原始信息用户看不懂，改为通用说明（原文已写入日志）。
String themeErrorReason(Object e, {bool update = false}) {
  if (e is ThemeException) {
    final known = [
      i18n.t('theme_import_err_empty'),
      i18n.t('theme_import_err_too_large'),
      i18n.t('theme_import_err_no_name'),
      i18n.t('theme_import_err_url'),
      i18n.t('theme_import_err_too_many', {'max': maxImportedThemes}),
    ];
    if (known.contains(e.message)) return e.message;
  }
  return i18n.t(update ? 'failure_check_network' : 'theme_import_failed_tip');
}

/// 确认后删除导入的主题；若它正被某一侧使用，该侧回退到默认主题。返回是否已删除。
Future<bool> confirmRemoveTheme(BuildContext context, ThemeScript s) async {
  final r = await showIosAlert(
    context: context,
    title: i18n.t('theme_remove_title'),
    message: i18n.t('theme_remove_message', {'name': s.name}),
    actions: [
      IosAlertAction(i18n.t('cancel'), cancel: true),
      IosAlertAction(i18n.t('theme_remove'), destructive: true),
    ],
  );
  if (r != 1) return false;
  final used = slotThemeId(false) == s.id || slotThemeId(true) == s.id;
  await removeThemeScript(s.id);
  if (slotThemeId(false) == s.id) await core_theme.selectTheme(defaultLightThemeId, dark: false);
  if (slotThemeId(true) == s.id) await core_theme.selectTheme(defaultDarkThemeId, dark: true);
  if (used) await core_theme.refreshTheme();
  return true;
}
