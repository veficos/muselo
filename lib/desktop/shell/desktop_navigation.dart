import 'dart:async';

import 'package:flutter/widgets.dart';

import 'settings_window.dart' show desktopSettingsVisible;
import '../../navigation/screen_names.dart' show playDetailScreen;

import '../../core/common.dart' show setNavActiveId;
import '../../event/state_event.dart';
import '../../navigation/navigation.dart' show canPopAppPage, invokeDefaultBackPressHandler;
import '../../store/common/state.dart';
import '../../utils/hooks/use_back_handler.dart' show dispatchBackHandlers;

/// 桌面版的「返回」：标题栏返回按钮、Esc、Alt+←（macOS ⌘[）和鼠标侧键共用。
///
/// 顺序与浏览器、Finder 的习惯一致——先关掉最上面的页面（歌单详情、播放详情…），
/// 再退出页面内的下一级（收藏页的某个列表 → 列表网格、设置的子页），最后回到上一个侧边栏页面。
/// 桌面上不会走系统返回路由，因此返回到底也不会退出应用。
class DesktopNavigation {
  DesktopNavigation._();
  static final DesktopNavigation instance = DesktopNavigation._();

  final List<String> _history = [];
  String _current = commonState.navActiveId;
  bool _goingBack = false;
  bool _listening = false;

  /// 导航（侧边栏切换、页面推入弹出）后递增，返回按钮据此刷新可用状态。
  final ValueNotifier<int> revision = ValueNotifier(0);

  void init() {
    if (_listening) return;
    _listening = true;
    _current = commonState.navActiveId;
    stateEvent.on('navActiveIdUpdated', _onNav);
  }

  void _onNav(String id) {
    if (id == _current) return;
    if (_goingBack) {
      if (_history.isNotEmpty && _history.last == id) _history.removeLast();
    } else {
      _history.remove(_current);
      _history.add(_current);
      if (_history.length > 30) _history.removeAt(0);
    }
    _current = id;
    revision.value++;
  }

  /// 页面推入或弹出（由 [DesktopRouteObserver] 通知）。
  void routesChanged() => revision.value++;

  bool get canGoBack => canPopAppPage || _history.any((id) => id != _current);

  Future<void> goBack() async {
    if (canPopAppPage) {
      await invokeDefaultBackPressHandler();
      routesChanged();
      return;
    }
    _goingBack = true;
    try {
      if (dispatchBackHandlers()) return;
      while (_history.isNotEmpty) {
        final id = _history.removeLast();
        if (id == _current) continue;
        setNavActiveId(id);
        break;
      }
    } finally {
      _goingBack = false;
      revision.value++;
    }
  }
}

/// 「正在播放」是否在最上层。打开时窗口外壳收起侧边栏与顶栏，让它铺满整个窗口（底部播放条保留）。
final ValueNotifier<bool> desktopNowPlayingOpen = ValueNotifier(false);

class DesktopRouteObserver extends NavigatorObserver {
  final List<Route<dynamic>> _stack = [];

  void _changed() {
    desktopNowPlayingOpen.value = _stack.isNotEmpty && _stack.last.settings.name == playDetailScreen;
    WidgetsBinding.instance.addPostFrameCallback((_) => DesktopNavigation.instance.routesChanged());
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    // 设置里打开了新页面（主题管理、导入音源等）：关掉设置窗口，让页面显示在主窗口里。
    if (route is PageRoute) desktopSettingsVisible.value = false;
    _changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _changed();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (newRoute != null) {
      if (i >= 0) {
        _stack[i] = newRoute;
      } else {
        _stack.add(newRoute);
      }
    } else if (i >= 0) {
      _stack.removeAt(i);
    }
    _changed();
  }
}

void unawaitedBack() => unawaited(DesktopNavigation.instance.goBack());

/// 每次递增表示「请把键盘焦点放进搜索框」（搜索页的输入框监听它，见 [consumeDesktopSearchFocus]）。
final ValueNotifier<int> desktopSearchFocusRequest = ValueNotifier(0);
int _handledSearchFocus = 0;

/// 进入搜索页并把光标放进搜索框（侧边栏搜索框、⌘F / Ctrl+F）。
void openDesktopSearch() {
  setNavActiveId('nav_search');
  desktopSearchFocusRequest.value++;
}

/// 搜索输入框调用：有尚未处理的聚焦请求时返回 true 并标记为已处理。
bool consumeDesktopSearchFocus() {
  if (desktopSearchFocusRequest.value == _handledSearchFocus) return false;
  _handledSearchFocus = desktopSearchFocusRequest.value;
  return true;
}
