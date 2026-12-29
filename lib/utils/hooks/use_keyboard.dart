import 'package:flutter/widgets.dart';

import '../native_modules/keyboard.dart';

/// 软键盘状态。
class KeyboardInfo {
  final bool keyboardShown;
  const KeyboardInfo(this.keyboardShown);
}

/// 监听软键盘显示 / 隐藏并重建。
class KeyboardBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, KeyboardInfo info) builder;
  const KeyboardBuilder({super.key, required this.builder});

  @override
  State<KeyboardBuilder> createState() => _KeyboardBuilderState();
}

class _KeyboardBuilderState extends State<KeyboardBuilder> {
  KeyboardInfo _info = const KeyboardInfo(false);
  late final void Function() _removeListener;

  @override
  void initState() {
    super.initState();
    _removeListener = nativeKeyboard.addListener((shown, _) {
      if (!mounted) return;
      setState(() => _info = KeyboardInfo(shown));
    });
  }

  @override
  void dispose() {
    _removeListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _info);
}
