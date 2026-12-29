import 'package:flutter/widgets.dart';

import '../../components/ios/ios_alert.dart';
import '../../core/theme.dart' as core_theme;
import '../../core/theme_engine/registry.dart';
import '../../lang/i18n.dart';
import '../../theme/themes/index.dart';
import '../../utils/log.dart';
import '../../utils/tools.dart';

/// 检查导入主题的来源是否有新版本，有则更新并在主题正被使用时立即刷新；结果用 toast 告知。供主题设置页使用。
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
    // 这是用户主动触发的操作，失败时弹出可重试的警告框；原始错误（HTTP 状态、脚本报错）只写日志。
    log.error('theme update (${s.id}) failed: $e');
    await showFailureAlert(i18n.t('theme_update_failed'), message: themeErrorReason(e, update: true), onRetry: () => checkThemeUpdate(context, s));
  }
}

/// 导入或更新主题失败时展示给用户的原因。
/// 注册表抛出的已知本地化说明（脚本为空、过大、缺少 @name 等）直接展示；
/// HTTP 状态码、脚本报错等原始信息对用户无意义，换成通用说明（原文应由调用方写日志）。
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

/// 确认后删除导入的主题；若浅色或深色槽位正在使用它，该槽位回退到默认主题。返回是否已删除。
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
