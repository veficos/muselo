import '../../lang/i18n.dart' show i18n;
import '../../utils/tools.dart';
import '../common.dart';

/// 启动时定下界面语言：用设置里的语言，没有（首次启动）时跟随系统，系统语言不受支持则用英文。
/// 这里直接切换（不经 [setLanguage] 的下一帧切换），首页之前弹出的提示（防骗提示等）也用对的语言。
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
