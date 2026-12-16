import 'package:flutter/widgets.dart';

final List<bool Function()> _handlers = [];
bool _installed = false;

class _BackObserver extends WidgetsBindingObserver {
  @override
  Future<bool> didPopRoute() async {
    for (final h in _handlers.reversed.toList()) {
      if (h()) return true;
    }
    return false;
  }
}

/// 命令式注册，返回取消函数
void Function() addBackHandler(bool Function() handler) {
  if (!_installed) {
    _installed = true;
    WidgetsBinding.instance.addObserver(_BackObserver());
  }
  _handlers.add(handler);
  return () => _handlers.remove(handler);
}

class BackHandler extends StatefulWidget {
  final bool Function() onBack;
  final Widget child;
  const BackHandler({super.key, required this.onBack, required this.child});
  @override
  State<BackHandler> createState() => _BackHandlerState();
}

class _BackHandlerState extends State<BackHandler> {
  late final void Function() _remove;
  @override
  void initState() {
    super.initState();
    _remove = addBackHandler(() => widget.onBack());
  }

  @override
  void dispose() {
    _remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
