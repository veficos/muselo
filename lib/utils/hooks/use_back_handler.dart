import 'package:flutter/widgets.dart';

// 页面内的返回处理栈，后注册的优先；首次注册时才挂上系统返回监听。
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

/// 按后注册先询问的顺序调用页面内的返回处理（如收藏页从列表回到网格、设置子页返回），有一个处理了就返回 true。
/// 桌面标题栏的返回按钮和 Esc 调用它，而不走系统返回路由——桌面上那会直接退出应用。
bool dispatchBackHandlers() {
  for (final h in _handlers.reversed.toList()) {
    if (h()) return true;
  }
  return false;
}

/// 命令式注册返回处理（返回 true 表示已处理），返回取消注册的函数。
void Function() addBackHandler(bool Function() handler) {
  if (!_installed) {
    _installed = true;
    WidgetsBinding.instance.addObserver(_BackObserver());
  }
  _handlers.add(handler);
  return () => _handlers.remove(handler);
}

/// 在子树存活期间注册 [onBack] 作为返回处理。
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
