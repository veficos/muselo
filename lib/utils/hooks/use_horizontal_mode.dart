import 'package:flutter/widgets.dart';

import '../tools.dart';
import 'use_window_size.dart';

/// 按窗口尺寸判断是否为横屏布局并重建；高度为 0（尚未测得）时视为非横屏。
class HorizontalModeBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, bool isHorizontalMode) builder;
  const HorizontalModeBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => WindowSizeBuilder(
        builder: (context, size) => builder(context, size.height > 0 && isHorizontalMode(size.width, size.height)),
      );
}
