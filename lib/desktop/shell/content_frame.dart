import 'package:flutter/widgets.dart';

/// 桌面外壳的内容区在窗口里的位置。
///
/// 内容区里的页面（[PageContent]）照常画主题背景，但按窗口坐标对齐：背景图从窗口左上角铺起，
/// 和侧边栏、标题栏下面的背景连成一整张，看不出内容区的边界。不在桌面外壳里时为 null。
class DesktopContentFrame extends InheritedWidget {
  /// 内容区左上角相对窗口左上角的偏移。
  final Offset origin;
  final Size windowSize;
  const DesktopContentFrame({super.key, required this.origin, required this.windowSize, required super.child});

  static DesktopContentFrame? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<DesktopContentFrame>();

  @override
  bool updateShouldNotify(DesktopContentFrame old) => old.origin != origin || old.windowSize != windowSize;
}
