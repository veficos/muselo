import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

import '../utils/legacy_replacement.dart';
import '../utils/legacy_string.dart';
import '../utils/platform_features.dart' show isDesktopPlatform;

class LangInfo {
  final String name;
  final String locale;
  const LangInfo(this.name, this.locale);
}

const langList = [
  LangInfo('简体中文', 'zh_cn'),
  LangInfo('繁體中文', 'zh_tw'),
  LangInfo('English', 'en_us'),
];

const _langFiles = {'zh_cn': 'zh-cn', 'zh_tw': 'zh-tw', 'en_us': 'en-us'};

class I18n extends ChangeNotifier {
  String locale = 'zh_cn';
  final String fallbackLocale = 'zh_cn';
  List<String> get availableLocales => _langFiles.keys.toList();
  final Map<String, Map<String, String>> messages = {};
  Map<String, String> get message => messages[locale] ?? const {};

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

  String getMessage(String key, [Map<String, Object?>? val]) {
    final targetMessage = message[key] ?? messages[fallbackLocale]?[key] ?? '';
    return val != null ? fillMessage(targetMessage, val) : targetMessage;
  }

  String t(String key, [Map<String, Object?>? val]) => getMessage(key, val);
}

final i18n = I18n();

final _zhCnTap = RegExp('轻点|点按');
final _zhTwTap = RegExp('輕點|點按');
final _enTap = RegExp(r'\b([Tt])ap(ping|ped|s)?\b');

/// 桌面（Windows / macOS / Linux）的文案：语言文件里 `xxx@desktop` 键覆盖同名的 `xxx`（触屏操作在 PC 上
/// 换成双击、右键等说法），其余文案里的「轻点 / 點按 / Tap」统一换成「点击 / Click」。
/// 「长按」各处的 PC 说法不同（右键、拖动…），只靠 `@desktop` 键逐条覆盖，不自动替换。
/// 后缀用 `@`：已有的键名里就有 `_desktop`（setting_lyric_desktop「桌面歌词」），不能当覆盖键。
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

void setLanguage(String lang) => i18n.setLanguage(lang);

/// Widget 中使用：`context.t('key')`，语言切换时自动重建（需在 I18nScope 之下）
class I18nScope extends InheritedNotifier<I18n> {
  I18nScope({super.key, required super.child}) : super(notifier: i18n);
  static I18n of(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<I18nScope>();
    return i18n;
  }
}

extension I18nContext on BuildContext {
  String t(String key, [Map<String, Object?>? val]) => I18nScope.of(this).t(key, val);
}
