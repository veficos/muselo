import 'package:flutter/widgets.dart';

import '../../desktop/shell/content_frame.dart';

import '../window_size_tools.dart';

/// 监听窗口尺寸（windowSizeTools，由 SizeView 维护）并重建。
class WindowSizeBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, Size size) builder;
  const WindowSizeBuilder({super.key, required this.builder});
  @override
  State<WindowSizeBuilder> createState() => _WindowSizeBuilderState();
}

class _WindowSizeBuilderState extends State<WindowSizeBuilder> {
  late Size size = windowSizeTools.getSize();
  late final void Function() _remove;

  @override
  void initState() {
    super.initState();
    _remove = windowSizeTools.onSizeChanged((s) {
      if (mounted) setState(() => size = s);
    });
  }

  @override
  void dispose() {
    _remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 桌面外壳中的页面只占内容区，应按内容区大小排版；外壳把内容区大小放在 MediaQuery 里。
    if (DesktopContentFrame.maybeOf(context) != null) return widget.builder(context, MediaQuery.sizeOf(context));
    return widget.builder(context, size);
  }
}
