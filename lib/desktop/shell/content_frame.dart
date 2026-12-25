import 'package:flutter/widgets.dart';

/// 向下传递桌面外壳中内容区在窗口内的位置。
///
/// 内容区里的页面（[PageContent]）照常绘制主题背景，但按窗口坐标对齐：背景图从窗口左上角开始铺，
/// 与侧边栏、标题栏下方的背景连成一整张，看不出内容区的边界。不在桌面外壳中时 [maybeOf] 返回 null。
class DesktopContentFrame extends InheritedWidget {
  /// 内容区左上角相对窗口左上角的偏移（逻辑像素）。
  final Offset origin;
  final Size windowSize;
  const DesktopContentFrame({super.key, required this.origin, required this.windowSize, required super.child});

  static DesktopContentFrame? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<DesktopContentFrame>();

  @override
  bool updateShouldNotify(DesktopContentFrame old) => old.origin != origin || old.windowSize != windowSize;
}
