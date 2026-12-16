import '../../lang/i18n.dart' show i18n;
import '../../utils/tools.dart';
import '../../utils/legacy_type_error.dart';
import '../common.dart';

Future<void> initI18n(Map<String, dynamic> setting) async {
  dynamic lang = setting['common.langId'];
  await i18n.load();
  if (lang == null || !i18n.availableLocales.contains(lang)) {
    final systemLocale = await getDeviceLanguage();
    if (systemLocale == null) {
      throw LegacyTypeError("Cannot read property 'toLowerCase' of null");
    }
    final deviceLanguage = systemLocale.toLowerCase();
    lang = i18n.availableLocales.contains(deviceLanguage) ? deviceLanguage : 'en_us';
    updateSetting({'common.langId': lang});
  }
  setLanguage(lang);
}
