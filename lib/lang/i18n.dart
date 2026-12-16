import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

import '../utils/legacy_replacement.dart';
import '../utils/legacy_string.dart';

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
      messages[e.key] = (jsonDecode(s) as Map).map((k, v) => MapEntry(k.toString(), v.toString()));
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
