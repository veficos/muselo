import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import '../../lang/i18n.dart';
import 'overlay_localizations.dart';

// 根 Overlay 位于 MaterialApp 之上，取不到 MaterialApp 提供的 Localizations。输入框的文字选择菜单（拷贝 / 粘贴）
// 插在根 Overlay 里，iOS 上要按 CupertinoLocalizations 取按钮文字，缺失时每帧报 Null check。
// 因此给根 Overlay 单独提供与 App 语言一致的本地化。
Locale _overlayLocale(String appLocale) => switch (appLocale) {
  'zh_tw' => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW'),
  'en_us' => const Locale('en', 'US'),
  _ => const Locale('zh', 'CN'),
};

/// 显示在宿主根 Overlay 上、位于应用内容之上的模态窗口。最顶层的可见窗口先于应用 Navigator 消费返回键 / Esc。
/// 窗口的所有者仍留在原来的 widget 子树中。
abstract interface class MuseloModalWindow {
  /// 当前是否可见且处于显示状态。
  bool get windowVisible;
  /// 返回键 / Esc 请求关闭；是否真的关闭由窗口自己决定。
  void requestWindowClose();
  /// App 回到前台时调用，恢复曾因被新页面覆盖而离屏的窗口。
  void resumeWindow();
}

/// 模态窗口的宿主：提供根 Overlay，按注册顺序管理 [MuseloModalWindow]，统一处理返回键与 Esc，
/// 并为 Overlay 补上本地化与桌面默认快捷键。应用内容作为 Overlay 的第一个 entry。
class MuseloModalHost extends StatefulWidget {
  final Widget child;
  const MuseloModalHost({super.key, required this.child});

  static MuseloModalHostState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ModalHostScope>()?.host;

  @override
  State<MuseloModalHost> createState() => MuseloModalHostState();
}

class MuseloModalHostState extends State<MuseloModalHost> with WidgetsBindingObserver {
  static MuseloModalHostState? _current;

  /// 最顶层的 Overlay（在所有 sheet / 弹窗之上），供 HUD 提示使用。
  static OverlayState? get rootOverlay => _current?._overlayKey.currentState;

  /// 是否有可见弹窗；桌面全局快捷键在弹窗打开时让位给弹窗。
  static bool get hasVisibleWindow => _current?._topWindow != null;

  final _overlayKey = GlobalKey<OverlayState>();
  final List<MuseloModalWindow> _windows = [];
  late final OverlayEntry _application = OverlayEntry(
    builder: (_) => widget.child,
  );

  /// 注册（或移到最上层）一个窗口。
  void register(MuseloModalWindow window) {
    _windows.remove(window);
    _windows.add(window);
  }

  void unregister(MuseloModalWindow window) => _windows.remove(window);

  MuseloModalWindow? get _topWindow =>
      _windows.reversed.where((window) => window.windowVisible).firstOrNull;

  KeyEventResult _handleKey(KeyEvent event) {
    final window = _topWindow;
    if (window == null ||
        (event.logicalKey != LogicalKeyboardKey.escape &&
            event.logicalKey != LogicalKeyboardKey.goBack)) {
      return KeyEventResult.ignored;
    }
    if (event is KeyUpEvent) window.requestWindowClose();
    return KeyEventResult.handled;
  }

  @override
  void initState() {
    super.initState();
    _current = this;
    WidgetsBinding.instance.addObserver(this);
    // 用 early handler 抢在焦点树之前处理，弹窗里的输入框不会先吃掉 Esc。
    FocusManager.instance.addEarlyKeyEventHandler(_handleKey);
  }

  @override
  Future<bool> didPopRoute() async {
    final window = _topWindow;
    if (window == null) return false;
    window.requestWindowClose();
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    for (final window in [..._windows]) {
      window.resumeWindow();
    }
  }

  @override
  void didUpdateWidget(covariant MuseloModalHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _application.markNeedsBuild();
  }

  @override
  void dispose() {
    if (identical(_current, this)) _current = null;
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeEarlyKeyEventHandler(_handleKey);
    _windows.clear();
    _application.remove();
    _application.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ModalHostScope(
    host: this,
    child: Localizations(
      locale: _overlayLocale(I18nScope.of(context).locale),
      delegates: OverlayLocalizations.delegates,
      // 保持原来的 LTR，避免本地化改变整体布局方向。
      child: Directionality(
        textDirection: TextDirection.ltr,
        // 根 Overlay 在 MaterialApp 之外，拿不到 WidgetsApp 提供的默认快捷键：弹窗里的输入框在桌面上按退格、方向键、
        // Ctrl+A 等都没反应（中文输入法组字不走按键，所以仍能打字）。这里按 WidgetsApp 的顺序补上；
        // 应用本身的路由仍以 MaterialApp 里那一套为准。
        child: Shortcuts(
          shortcuts: WidgetsApp.defaultShortcuts,
          child: DefaultTextEditingShortcuts(
            child: Actions(
              actions: WidgetsApp.defaultActions,
              child: Overlay(key: _overlayKey, initialEntries: [_application]),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ModalHostScope extends InheritedWidget {
  final MuseloModalHostState host;
  const _ModalHostScope({required this.host, required super.child});
  @override
  bool updateShouldNotify(_ModalHostScope oldWidget) => oldWidget.host != host;
}
