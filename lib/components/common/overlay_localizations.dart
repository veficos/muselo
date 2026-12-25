import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 根 Overlay 的本地化：只覆盖 App 支持的三种语言里，文字选择菜单等系统控件会用到的文案；其余语言回退到英文默认值。
/// 不引入 flutter_localizations（它带着八十多种语言的全部文案和 intl，约 200 KB）。
class OverlayLocalizations {
  OverlayLocalizations._();

  static const delegates = <LocalizationsDelegate<Object>>[
    _MaterialDelegate(),
    _CupertinoDelegate(),
    DefaultWidgetsLocalizations.delegate,
  ];
}

// 返回顺序：[cut, copy, paste, selectAll, lookUp, searchWeb, share, ok, cancel, close]；非中文返回 null。
List<String>? _labels(Locale locale) {
  if (locale.languageCode != 'zh') return null;
  final hant = locale.scriptCode == 'Hant' || locale.countryCode == 'TW' || locale.countryCode == 'HK';
  return hant
      ? const ['剪下', '複製', '貼上', '全選', '查詢', '搜尋', '分享', '確定', '取消', '關閉']
      : const ['剪切', '复制', '粘贴', '全选', '查询', '搜索', '分享', '确定', '取消', '关闭'];
}

class _MaterialDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _MaterialDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MaterialLocalizations> load(Locale locale) {
    final l = _labels(locale);
    return SynchronousFuture(l == null ? const DefaultMaterialLocalizations() : _ZhMaterial(l));
  }

  @override
  bool shouldReload(_MaterialDelegate old) => false;
}

class _CupertinoDelegate extends LocalizationsDelegate<CupertinoLocalizations> {
  const _CupertinoDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<CupertinoLocalizations> load(Locale locale) {
    final l = _labels(locale);
    return SynchronousFuture(l == null ? const DefaultCupertinoLocalizations() : _ZhCupertino(l));
  }

  @override
  bool shouldReload(_CupertinoDelegate old) => false;
}

class _ZhMaterial extends DefaultMaterialLocalizations {
  final List<String> l;
  const _ZhMaterial(this.l);
  @override
  String get cutButtonLabel => l[0];
  @override
  String get copyButtonLabel => l[1];
  @override
  String get pasteButtonLabel => l[2];
  @override
  String get selectAllButtonLabel => l[3];
  @override
  String get lookUpButtonLabel => l[4];
  @override
  String get searchWebButtonLabel => l[5];
  @override
  String get shareButtonLabel => l[6];
  @override
  String get okButtonLabel => l[7];
  @override
  String get cancelButtonLabel => l[8];
  @override
  String get closeButtonLabel => l[9];
}

class _ZhCupertino extends DefaultCupertinoLocalizations {
  final List<String> l;
  const _ZhCupertino(this.l);
  @override
  String get cutButtonLabel => l[0];
  @override
  String get copyButtonLabel => l[1];
  @override
  String get pasteButtonLabel => l[2];
  @override
  String get selectAllButtonLabel => l[3];
  @override
  String get lookUpButtonLabel => l[4];
  @override
  String get searchWebButtonLabel => l[5];
  @override
  String get shareButtonLabel => l[6];
  @override
  String get cancelButtonLabel => l[8];
}
