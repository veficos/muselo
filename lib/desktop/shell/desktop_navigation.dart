import 'dart:async';

import 'package:flutter/widgets.dart';

import 'settings_window.dart' show desktopSettingsVisible;
import '../../navigation/screen_names.dart' show playDetailScreen;

import '../../core/common.dart' show setNavActiveId;
import '../../event/state_event.dart';
import '../../navigation/navigation.dart' show canPopAppPage, invokeDefaultBackPressHandler;
import '../../store/common/state.dart';
import '../../utils/hooks/use_back_handler.dart' show dispatchBackHandlers;

/// 桌面版的「返回」逻辑，标题栏返回按钮、Esc、Alt+←（macOS 为 ⌘[）和鼠标侧键共用。
///
/// 顺序与浏览器、Finder 的习惯一致：先关闭最上层的页面（歌单详情、播放详情等），
/// 再退出页面内的下一级（收藏页的某个列表 → 列表网格、设置子页），最后回到上一个侧边栏页面。
/// 桌面不走系统返回路由，所以返回到底也不会退出应用。
class DesktopNavigation {
  DesktopNavigation._();
  static final DesktopNavigation instance = DesktopNavigation._();

  /// 侧边栏页面的访问历史（去重，最多 30 条）。
  final List<String> _history = [];
  String _current = commonState.navActiveId;
  /// 正在执行返回：此时收到的导航事件是返回造成的，要弹出历史而不是压入。
  bool _goingBack = false;
  bool _listening = false;

  /// 每次导航（侧边栏切换、页面推入或弹出）后递增，返回按钮据此刷新可用状态。
  final ValueNotifier<int> revision = ValueNotifier(0);

  /// 开始监听侧边栏切换；重复调用无效。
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

  /// 页面推入或弹出，由 [DesktopRouteObserver] 通知。
  void routesChanged() => revision.value++;

  /// 是否还有可返回的目标（可弹出的页面或侧边栏历史）。
  bool get canGoBack => canPopAppPage || _history.any((id) => id != _current);

  /// 执行一次返回：有页面就弹出页面；否则先交给页面内注册的返回处理器（退出下一级），
  /// 都没有处理时回到上一个侧边栏页面。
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

/// 「正在播放」是否位于最上层。打开时窗口外壳让开侧边栏与顶栏，使它铺满整个窗口（底部播放条保留）。
final ValueNotifier<bool> desktopNowPlayingOpen = ValueNotifier(false);

/// 挂在根导航器上：跟踪路由栈，更新 [desktopNowPlayingOpen] 并通知 [DesktopNavigation] 刷新返回状态。
class DesktopRouteObserver extends NavigatorObserver {
  final List<Route<dynamic>> _stack = [];

  void _changed() {
    desktopNowPlayingOpen.value = _stack.isNotEmpty && _stack.last.settings.name == playDetailScreen;
    WidgetsBinding.instance.addPostFrameCallback((_) => DesktopNavigation.instance.routesChanged());
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    // 在设置里打开了新页面（主题管理、导入音源等）：关掉设置窗口，让页面显示在主窗口中。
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

/// 不等待结果地执行一次返回，供回调使用。
void unawaitedBack() => unawaited(DesktopNavigation.instance.goBack());

/// 每次递增表示「请把键盘焦点放进搜索框」；搜索页的输入框监听它，并用 [consumeDesktopSearchFocus] 消费。
final ValueNotifier<int> desktopSearchFocusRequest = ValueNotifier(0);
int _handledSearchFocus = 0;

/// 进入搜索页并把光标放进搜索框（侧边栏搜索框、⌘F / Ctrl+F 触发）。
void openDesktopSearch() {
  setNavActiveId('nav_search');
  desktopSearchFocusRequest.value++;
}

/// 供搜索输入框调用：有尚未处理的聚焦请求时返回 true 并将其标记为已处理。
bool consumeDesktopSearchFocus() {
  if (desktopSearchFocusRequest.value == _handledSearchFocus) return false;
  _handledSearchFocus = desktopSearchFocusRequest.value;
  return true;
}
