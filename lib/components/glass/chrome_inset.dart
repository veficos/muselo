import 'package:flutter/widgets.dart';

/// 底部浮动区（迷你播放器 / 导航胶囊）占据的高度，由页面外壳提供；列表据此在末尾留白、浮动按钮据此避让。
class ChromeInset extends InheritedWidget {
  final double bottom;
  const ChromeInset({super.key, required this.bottom, required super.child});

  static double bottomOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ChromeInset>()?.bottom ?? 0;

  @override
  bool updateShouldNotify(ChromeInset oldWidget) => oldWidget.bottom != bottom;
}

/// 列表末尾留出底部浮动区高度的空白（盒子版）。
class ChromeBottomSpacer extends StatelessWidget {
  const ChromeBottomSpacer({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(height: ChromeInset.bottomOf(context));
}

/// 列表末尾留出底部浮动区高度的空白（Sliver 版）。
class SliverChromeBottomSpacer extends StatelessWidget {
  const SliverChromeBottomSpacer({super.key});
  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(child: SizedBox(height: ChromeInset.bottomOf(context)));
}

/// 浮在列表上方的顶栏高度：列表从顶栏下面滚过，内容开头需留出这段空白。
class ChromeTopInset extends InheritedWidget {
  final double top;
  const ChromeTopInset({super.key, required this.top, required super.child});

  static double topOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ChromeTopInset>()?.top ?? 0;

  @override
  bool updateShouldNotify(ChromeTopInset oldWidget) => oldWidget.top != top;
}
