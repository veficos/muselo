import 'package:flutter/widgets.dart';

import '../tools.dart';
import 'use_window_size.dart';

class HorizontalModeBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, bool isHorizontalMode) builder;
  const HorizontalModeBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => WindowSizeBuilder(
        builder: (context, size) => builder(context, size.height > 0 && isHorizontalMode(size.width, size.height)),
      );
}
