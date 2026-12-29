import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

import '../utils/legacy_replacement.dart';
import '../utils/legacy_string.dart';
import '../utils/platform_features.dart' show isDesktopPlatform;

/// 语言选项：显示名与 locale 代码（如 `zh_cn`）。
class LangInfo {
  final String name;
  final String locale;
  const LangInfo(this.name, this.locale);
}

/// 设置页可选的语言。
const langList = [
  LangInfo('简体中文', 'zh_cn'),
  LangInfo('繁體中文', 'zh_tw'),
  LangInfo('English', 'en_us'),
];

/// locale → assets/lang 下的文件名。
const _langFiles = {'zh_cn': 'zh-cn', 'zh_tw': 'zh-tw', 'en_us': 'en-us'};

/// 多语言文案：从 assets/lang 加载全部语言，按当前 [locale] 取文案，缺失时回退到简体中文。
/// 切换语言时通知监听者（[I18nScope] 据此重建界面）。
class I18n extends ChangeNotifier {
  String locale = 'zh_cn';
  final String fallbackLocale = 'zh_cn';
  List<String> get availableLocales => _langFiles.keys.toList();
  final Map<String, Map<String, String>> messages = {};
  Map<String, String> get message => messages[locale] ?? const {};

  /// 加载所有语言文件（已加载的跳过）；桌面平台会先经 [desktopWording] 改写文案。
  Future<void> load() async {
    for (final e in _langFiles.entries) {
      if (messages.containsKey(e.key)) continue;
      final s = await rootBundle.loadString('assets/lang/${e.value}.json');
      final map = (jsonDecode(s) as Map).map((k, v) => MapEntry(k.toString(), v.toString()));
      messages[e.key] = isDesktopPlatform ? desktopWording(map) : map;
    }
  }

  void setLanguage(String l) {
    locale = l;
    notifyListeners();
  }

  /// 把 [message] 中的 `{key}` 占位符替换为 [vals] 中对应的值。
  String fillMessage(String message, Map<String, Object?> vals) {
    for (final e in vals.entries) {
      message = replaceWithJsTokens(
        message,
        RegExp('{${e.key}}'),
        legacyString(e.value),
        replaceAll: true,
      );
    }
    return message;
  }

  /// 取文案 [key]：当前语言 → 回退语言 → 空串；给了 [val] 时填充占位符。
  String getMessage(String key, [Map<String, Object?>? val]) {
    final targetMessage = message[key] ?? messages[fallbackLocale]?[key] ?? '';
    return val != null ? fillMessage(targetMessage, val) : targetMessage;
  }

  /// [getMessage] 的简写。
  String t(String key, [Map<String, Object?>? val]) => getMessage(key, val);
}

/// 全局多语言实例。
final i18n = I18n();

final _zhCnTap = RegExp('轻点|点按');
final _zhTwTap = RegExp('輕點|點按');
final _enTap = RegExp(r'\b([Tt])ap(ping|ped|s)?\b');

/// 生成桌面（Windows / macOS / Linux）文案：语言文件中 `xxx@desktop` 键覆盖同名的 `xxx`（触屏操作在 PC 上改成双击、右键等说法），
/// 其余文案中的「轻点 / 点按 / 輕點 / 點按 / Tap」统一换成「点击 / 點擊 / Click」。
/// 「长按」在各处对应的 PC 操作不同（右键、拖动等），只能靠 `@desktop` 键逐条覆盖，不做自动替换。
/// 覆盖键后缀用 `@`：现有键名里已有 `_desktop`（如 setting_lyric_desktop「桌面歌词」），不能拿它当覆盖标记。
@visibleForTesting
Map<String, String> desktopWording(Map<String, String> map) {
  final out = <String, String>{};
  for (final MapEntry(:key, :value) in map.entries) {
    if (key.endsWith('@desktop')) continue;
    final override = map['$key@desktop'];
    out[key] = override ??
        value
            .replaceAll(_zhCnTap, '点击')
            .replaceAll(_zhTwTap, '點擊')
            .replaceAllMapped(_enTap, (m) => '${m[1] == 'T' ? 'C' : 'c'}lick${switch (m[2]) { 'ping' => 'ing', 'ped' => 'ed', 's' => 's', _ => '' }}');
  }
  return out;
}

/// 切换界面语言。
void setLanguage(String lang) => i18n.setLanguage(lang);

/// 让 Widget 用 `context.t('key')` 取文案，并在语言切换时自动重建；需位于 [I18nScope] 之下。
class I18nScope extends InheritedNotifier<I18n> {
  I18nScope({super.key, required super.child}) : super(notifier: i18n);
  static I18n of(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<I18nScope>();
    return i18n;
  }
}

/// `context.t(key)`：取文案并订阅语言变化。
extension I18nContext on BuildContext {
  String t(String key, [Map<String, Object?>? val]) => I18nScope.of(this).t(key, val);
}
