import '../../lang/i18n.dart' show i18n;
import '../../utils/tools.dart';
import '../common.dart';

/// 启动时确定界面语言：优先用设置里的语言；没有（首次启动）或不受支持时跟随系统，系统语言也不支持则用英文。
///
/// 这里直接同步切换，不经 [setLanguage] 的下一帧切换，保证首页出现前弹出的提示（如防骗提示）也是正确的语言。
Future<void> initI18n(Map<String, dynamic> setting) async {
  var lang = setting['common.langId'];
  await i18n.load();
  if (lang is! String || !i18n.availableLocales.contains(lang)) {
    final device = (await getDeviceLanguage())?.toLowerCase();
    lang = device != null && i18n.availableLocales.contains(device) ? device : 'en_us';
    updateSetting({'common.langId': lang});
  }
  i18n.setLanguage(lang);
}
