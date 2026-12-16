import 'package:flutter/widgets.dart';

import '../window_size_tools.dart';

/// 窗口尺寸构建器：监听 windowSizeTools（由 SizeView 维护）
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
  Widget build(BuildContext context) => widget.builder(context, size);
}
