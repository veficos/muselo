import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../lang/i18n.dart';

/// 根 Overlay 在 MaterialApp 之上，取不到 MaterialApp 提供的 Localizations。
/// 输入框的文字选择菜单（拷贝/粘贴）插在根 Overlay 里，iOS 上按 CupertinoLocalizations 取按钮文字，
/// 缺失时每帧报 Null check。这里给根 Overlay 单独提供与 App 语言一致的本地化。
Locale _overlayLocale(String appLocale) => switch (appLocale) {
  'zh_tw' => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW'),
  'en_us' => const Locale('en', 'US'),
  _ => const Locale('zh', 'CN'),
};

/// A modal window shown on the host's root Overlay, above the application
/// content. The topmost visible one consumes back/Escape before the app
/// Navigator. The owner remains in its original widget subtree.
abstract interface class MuseloModalWindow {
  bool get windowVisible;
  void requestWindowClose();
  void resumeWindow();
}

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

  /// 是否有可见的弹窗（桌面全局快捷键在弹窗打开时让位给弹窗）。
  static bool get hasVisibleWindow => _current?._topWindow != null;

  final _overlayKey = GlobalKey<OverlayState>();
  final List<MuseloModalWindow> _windows = [];
  late final OverlayEntry _application = OverlayEntry(
    builder: (_) => widget.child,
  );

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
      delegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      // 保持原来的 LTR，避免本地化改变整体布局方向。
      child: Directionality(
        textDirection: TextDirection.ltr,
        // 根 Overlay 在 MaterialApp 之外，拿不到 WidgetsApp 提供的默认快捷键：弹窗里的输入框
        // 在桌面上按退格、方向键、Ctrl+A 等都没反应（中文输入法组字不走按键所以能打字）。
        // 按 WidgetsApp 的顺序补上；应用本身的路由仍以 MaterialApp 里那一套为准。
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
