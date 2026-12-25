import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_list.dart';

/// 自带组标题的设置项（内部渲染 SubTitle）。放进 [Section] 时单独成组，不并入相邻卡片。
mixin SettingSubSection on Widget {}

/// 设置页的分组：把连续的普通行合并成 iOS 卡片，遇到 [SettingSubSection] / [SubSectionBreak] 时断开。
///
/// 组标题 [title] 只加在第一张卡片上（与页面标题相同时省略），[footer] 只加在最后一张卡片上。
class Section extends StatelessWidget {
  final String title;
  final String? footer;
  final List<Widget> children;
  const Section({super.key, required this.title, required this.children, this.footer});

  @override
  Widget build(BuildContext context) {
    final header = title.isEmpty || SettingPageTitleScope.isPageTitle(context, title) ? null : title;
    final out = <Widget>[];
    var rows = <Widget>[];
    var headerUsed = false;
    void flush({bool last = false}) {
      if (rows.isEmpty) return;
      out.add(IosSection(header: headerUsed ? null : header, footer: last ? footer : null, children: rows));
      headerUsed = true;
      rows = <Widget>[];
    }

    for (final child in children) {
      if (child is SettingSubSection || child is SubSectionBreak) {
        flush();
        headerUsed = true;
        out.add(child);
      } else {
        rows.add(child);
      }
    }
    flush(last: true);
    if (out.length == 1) return out.first;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: out);
  }
}

/// 直接放进 [Section] 的独立分组（自己负责画卡片），同样会断开相邻卡片。
class SubSectionBreak extends StatelessWidget {
  final Widget child;
  const SubSectionBreak({super.key, required this.child});
  @override
  Widget build(BuildContext context) => child;
}

/// 竖屏设置二级页提供的页面标题；与页面标题相同的分组标题会被省略。
class SettingPageTitleScope extends InheritedWidget {
  final String title;
  const SettingPageTitleScope({super.key, required this.title, required super.child});

  static bool isPageTitle(BuildContext context, String title) =>
      context.dependOnInheritedWidgetOfExactType<SettingPageTitleScope>()?.title == title;

  @override
  bool updateShouldNotify(SettingPageTitleScope oldWidget) => oldWidget.title != title;
}
