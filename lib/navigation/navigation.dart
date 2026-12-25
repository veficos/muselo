import '../utils/system_bar_insets.dart';
import 'dart:async';
import 'package:flutter/services.dart' show SystemNavigator;

import 'package:flutter/cupertino.dart' show CupertinoRouteTransitionMixin;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, defaultTargetPlatform, TargetPlatform;
import '../utils/native_modules/app_state.dart';

import '../core/common.dart' show removeComponentId;
import '../components/ios/ios_theme.dart';
import '../theme/theme.dart';
import '../theme/tokens/tokens.dart' show MuseloMotion;
import 'navigator_key.dart';
import 'register_screens.dart';
import 'screen_names.dart';
import '../utils/frame.dart';
import '../utils/platform_features.dart' show isDesktopPlatform;
import '../utils/legacy_error.dart';

export 'navigator_key.dart';
export 'screen_names.dart';

// 应用导航层：在 Flutter Navigator 之上沿用 RN Navigation 的模型——每个页面实例有唯一 componentId，
// 页面归属于一个根栈（stackId），全屏弹窗（版本更新、同步模式）作为覆盖层叠在根栈之上。
// 同时负责页面「显示」回调、iOS 风格页面路由、启动事件分发，以及 Android Activity 重建时的界面重置。
int _idCounter = 0;
String? _stackId;
String _genId(String name) => '${name}_${++_idCounter}';

/// componentId → 路由；覆盖层不在其中。
final Map<String, Route<dynamic>> _routes = {};
final Map<String, List<void Function()>> _dismissHandlers = {};
final Map<String, List<void Function()>> _appearHandlers = {};
/// 每个页面尚未送达的「显示」回调的取消函数。
final Map<String, void Function()> _pendingAppear = {};

String? _idOf(Route<dynamic>? route) {
  final args = route?.settings.arguments;
  return args is _RouteArgs ? args.componentId : null;
}

/// 路由参数：页面 componentId 与创建时所在的根栈 id。
class _RouteArgs {
  final String componentId;
  final String? stackId;
  _RouteArgs(this.componentId) : stackId = _stackId;
}

void _emit(Map<String, List<void Function()>> map, String? id) {
  if (id == null) return;
  final list = map[id];
  if (list == null) return;
  for (final h in [...list]) {
    h();
  }
}

/// 在 [route] 真正显示后（推入转场完成，或上层页面 [exiting] 的退出转场完成后的下一帧）
/// 触发它的「显示」回调；同一页面再次安排时会取消上一次未送达的安排。
void _scheduleAppear(Route<dynamic>? route, {Route<dynamic>? exiting}) {
  final id = _idOf(route);
  if (id == null || route == null) return;
  _pendingAppear.remove(id)?.call();
  final transition = exiting ?? route;
  final animation = transition is TransitionRoute<dynamic>
      ? transition.animation
      : null;
  final target = exiting == null
      ? AnimationStatus.completed
      : AnimationStatus.dismissed;
  bool finished() =>
      animation == null ||
      (animation.status == target &&
          !(transition is ModalRoute<dynamic> && transition.offstage));
  var cancelled = false;
  late final void Function(AnimationStatus) listener;
  void cancel() {
    cancelled = true;
    animation?.removeStatusListener(listener);
  }

  void deliver() {
    animation?.removeStatusListener(listener);
    requestLayoutFrame(() {
      if (cancelled) return;
      _pendingAppear.remove(id);
      if (route.isActive && route.isCurrent) _emit(_appearHandlers, id);
    });
  }

  listener = (status) {
    if (status == target && finished()) deliver();
  };
  _pendingAppear[id] = cancel;
  requestLayoutFrame(() {
    if (cancelled) return;
    if (finished()) {
      deliver();
    } else {
      animation?.addStatusListener(listener);
    }
  });
}

void _handleRemoved(Route<dynamic> route) {
  final id = _idOf(route);
  if (id == null) return;
  _pendingAppear.remove(id)?.call();
  _routes.remove(id);
  _appearHandlers.remove(id);
}

/// 正在做退出转场的页面数。iOS 导航控制器在转场中不响应返回：连点两下返回，
/// 或点返回后马上按系统返回键，都只退一页，不会把下面那页也带走。
int _poppingPages = 0;

/// 页面转场（推入或退出）尚未结束，此时的返回请求一律忽略。仅限手机：PC 的返回（鼠标侧键、Alt+←）
/// 像浏览器一样，连按几次就退几页。
bool _transitionBusy(Route<dynamic> top) =>
    !isDesktopPlatform &&
    (_poppingPages > 0 ||
        (top is TransitionRoute<dynamic> && top.animation?.status == AnimationStatus.forward));

/// 导航观察者，挂到 MaterialApp.navigatorObservers：维护路由登记、退出转场计数，
/// 在页面出栈转场结束后移除其 componentId，并安排「显示」回调。
class MuseloNavigatorObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _scheduleAppear(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _handleRemoved(route);
    if (route is TransitionRoute<dynamic> && route is PageRoute) {
      _poppingPages++;
      unawaited(route.completed.whenComplete(() => _poppingPages--));
    }
    final id = _idOf(route);
    if (id != null) {
      if (route is TransitionRoute<dynamic>) {
        unawaited(route.completed.then((_) => removeComponentId(id)));
      } else {
        removeComponentId(id);
      }
    }
    if (route is PageRoute) _scheduleAppear(previousRoute, exiting: route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _handleRemoved(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _handleRemoved(oldRoute);
    _scheduleAppear(newRoute);
  }
}

/// 全局唯一的 [MuseloNavigatorObserver] 实例。
final museloNavigatorObserver = MuseloNavigatorObserver();

NavigatorState? get _nav => navigatorKey.currentState;

Widget _buildScreen(String name, String id, Map<String, dynamic> props) {
  final builder = screens[name];
  if (builder == null) throw Exception('Screen not registered: $name');
  return builder(id, props);
}

/// 页面根：用 c-content-background 填底的 Material，为页面提供 DefaultTextStyle，避免 Text 显示调试用的黄色双下划线。
/// 页面背景延伸到系统导航栏下方（edge-to-edge），底部安全区由 PageContent 在背景之上处理；
/// 首页由底部玻璃胶囊自行避让（见 HomeChromeInset）。
Widget _screenRoot(BuildContext context, Widget child) => Material(
  type: MaterialType.canvas,
  color: context.theme.color('c-content-background'),
  child: child,
);

/// iOS 页面路由：左右视差转场 + 从左边缘滑动返回（两者都由 CupertinoRouteTransitionMixin 提供，
/// 返回手势由其内部的 back gesture detector 处理）。
///
/// [modal] 为 true 时按 iOS「全屏模态」呈现：从下往上推入，底层页面不做视差，也不启用边缘返回手势；
/// 播放详情、首次启动的源仓库引导使用这种方式。
/// [swipeToDismiss]（仅模态有效，PC 不启用）：像 Apple Music 的「正在播放」一样可以下滑关闭。
class _IosPageRoute<T> extends PageRoute<T>
    with CupertinoRouteTransitionMixin<T> {
  _IosPageRoute({
    required String name,
    required this.id,
    required this.props,
    required this.duration,
    bool modal = false,
    this.swipeToDismiss = false,
  }) : super(
         settings: RouteSettings(name: name, arguments: _RouteArgs(id)),
         fullscreenDialog: modal,
       );

  final String id;
  final Map<String, dynamic> props;
  final Duration duration;
  final bool swipeToDismiss;

  /// 「减弱动态效果」下的转场时长：短暂淡入淡出即可，不必等满 420ms 的视差动画。
  static const _reducedDuration = Duration(milliseconds: 200);

  /// 系统「减弱动态效果」（iOS Reduce Motion / Android 移除动画）是否开启。
  /// 时长 getter 拿不到 context，所以直接读平台的无障碍开关（MediaQuery 的数据也来自这里）。
  static bool get _platformReduceMotion =>
      WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;

  Duration get _effectiveDuration =>
      _platformReduceMotion && duration > _reducedDuration ? _reducedDuration : duration;

  @override
  Duration get transitionDuration => _effectiveDuration;

  /// 转场中（推入尚未完成，或别的页面正在退出）不响应系统返回键，与 iOS 一致。
  @override
  RoutePopDisposition get popDisposition =>
      isCurrent && _transitionBusy(this) ? RoutePopDisposition.doNotPop : super.popDisposition;

  // —— 下滑关闭（模态）：手指直接驱动路由动画，与边缘返回手势一样走 userGesture 流程 ——
  bool _dismissing = false;

  /// 从按下到收尾动画结束期间为 true：转场改为线性，页面严格跟手（系统全屏模态转场总会给推入页套曲线）。
  bool _dismissGesture = false;

  static final _bottomUp = Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    if (_dismissGesture) return SlideTransition(position: animation.drive(_bottomUp), child: child);
    if (MuseloMotion.reduceMotion(context)) {
      // 减弱动态效果：横向视差 / 自下而上推入换成短淡入淡出（HIG：Reduce Motion 下用溶解代替滑动）。
      // 仍交给 mixin 构建，只是传入静止的动画，这样边缘返回手势检测器依然存在；手势驱动的仍是本路由的 controller，
      // 返回时页面跟手淡出。底层页面收到的是静止的 secondary 动画，因此也不再做视差。
      return super.buildTransitions(
        context,
        kAlwaysCompleteAnimation,
        kAlwaysDismissedAnimation,
        FadeTransition(opacity: animation, child: child),
      );
    }
    return super.buildTransitions(context, animation, secondaryAnimation, child);
  }

  bool _startDismiss() {
    final nav = navigator;
    if (nav == null || !isCurrent || nav.userGestureInProgress || _transitionBusy(this)) return false;
    if (animation?.status != AnimationStatus.completed) return false;
    _dismissGesture = true;
    nav.didStartUserGesture();
    _dismissing = true;
    return true;
  }

  void _stopDismissGesture(NavigatorState nav) {
    _dismissGesture = false;
    nav.didStopUserGesture();
  }

  void _updateDismiss(double fraction) {
    if (!_dismissing) return;
    controller!.value = (controller!.value - fraction).clamp(0.0, 1.0);
  }

  /// 松手收尾：快速下甩或已拖过约三成高度时关闭，否则弹回。[velocity] 为向下的速度（逻辑像素 / 秒）。
  void _endDismiss(double velocity) {
    if (!_dismissing) return;
    _dismissing = false;
    final nav = navigator!;
    final c = controller!;
    final close = velocity > 600 || (velocity > -300 && c.value < 0.7);
    if (close) {
      nav.pop();
    } else {
      c.animateTo(1, duration: MuseloMotion.fast, curve: Curves.easeOut);
    }
    if (c.isAnimating) {
      late final AnimationStatusListener listener;
      listener = (status) {
        if (status == AnimationStatus.forward || status == AnimationStatus.reverse) return;
        _stopDismissGesture(nav);
        c.removeStatusListener(listener);
      };
      c.addStatusListener(listener);
    } else {
      _stopDismissGesture(nav);
    }
  }

  @override
  Duration get reverseTransitionDuration => _effectiveDuration;

  @override
  String? get title => null;

  @override
  bool get maintainState => true;

  @override
  Widget buildContent(BuildContext context) {
    final page = _screenRoot(context, _buildScreen(settings.name!, id, props));
    if (!swipeToDismiss || !fullscreenDialog || isDesktopPlatform) return page;
    return _SwipeDownToDismiss(route: this, child: page);
  }
}

/// 模态页的下滑关闭：页面中的纵向滚动（歌词等）优先拿到手势；在滚不动的区域（封面、标题、控制区）下滑时
/// 整页跟手下移，松手时越过约三成高度或快速下甩就关闭，否则弹回。
class _SwipeDownToDismiss extends StatelessWidget {
  final _IosPageRoute<dynamic> route;
  final Widget child;
  const _SwipeDownToDismiss({required this.route, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: (_) => route._startDismiss(),
        onVerticalDragUpdate: (d) => route._updateDismiss((d.primaryDelta ?? 0) / c.maxHeight),
        onVerticalDragEnd: (d) => route._endDismiss(d.primaryVelocity ?? 0),
        onVerticalDragCancel: () => route._endDismiss(0),
        child: child,
      ),
    );
  }
}

/// 普通页面路由（iOS：右侧推入 + 边缘返回）。
Route<T> _pageRoute<T>(
  String name,
  String id,
  Map<String, dynamic> props, {
  Duration? duration,
  bool modal = false,
  bool swipeToDismiss = false,
}) {
  return _IosPageRoute<T>(
    name: name,
    id: id,
    props: props,
    duration: duration ?? IosMotion.page,
    modal: modal,
    swipeToDismiss: swipeToDismiss,
  );
}

/// 覆盖层（版本更新、同步模式弹窗）条目：叠在根栈之上，替换根页面时不受影响。
class NavigationOverlayEntry {
  final String componentId;
  final String name;
  const NavigationOverlayEntry(this.componentId, this.name);
}

/// Activity 代数：原生 Activity 被销毁或交接给新 Activity 时更新，MaterialApp 以它为 key 整体重建。
final _activityViewRevision = ValueNotifier<int>(0);
ValueListenable<int> get activityViewRevision => _activityViewRevision;
/// 已完成布局的 Activity 代数；启动回调要等新界面布局完成后才送达。
int _mountedActivityViewRevision = 0;

/// 旧的原生 Activity 被销毁或交接给新 Activity 时，清理旧界面的路由、覆盖层与回调，换新的导航 key，
/// 并把 [activityViewRevision] 推进到 [generation] 以重建界面。不比当前代数新的 [generation] 忽略。
void destroyActivityViews(int generation) {
  if (generation <= _activityViewRevision.value) return;
  for (final cancel in List<void Function()>.of(_pendingAppear.values)) {
    cancel();
  }
  _pendingAppear.clear();
  final destroyedIds = {
    ..._routes.keys,
    for (final overlay in _overlays.value) overlay.componentId,
  };
  for (final id in destroyedIds) {
    _appearHandlers.remove(id);
    _dismissHandlers.remove(id);
  }
  _routes.clear();
  _stackId = null;
  _overlays.value = const [];
  retireNavigatorKey();
  _activityViewRevision.value = generation;
}

/// 替换后的整棵 MaterialApp 已完成布局（由 main.dart 在帧回调中报告）。
void activityViewsMounted(int revision) {
  if (revision == activityViewRevision.value)
    _mountedActivityViewRevision = revision;
}

/// 当前显示的覆盖层列表。
final _overlays = ValueNotifier<List<NavigationOverlayEntry>>(const []);
ValueListenable<List<NavigationOverlayEntry>> get navigationOverlays =>
    _overlays;

/// 在根导航器之上叠放覆盖层页面的宿主，由 MaterialApp.builder 包在导航器外面。
class NavigationOverlayHost extends StatefulWidget {
  final Widget child;
  const NavigationOverlayHost({super.key, required this.child});
  @override
  State<NavigationOverlayHost> createState() => _NavigationOverlayHostState();
}

class _NavigationOverlayHostState extends State<NavigationOverlayHost> {
  @override
  void dispose() {
    _overlays.value = const [];
    super.dispose();
  }

  @override
  Widget build(
    BuildContext context,
  ) => ValueListenableBuilder<List<NavigationOverlayEntry>>(
    valueListenable: navigationOverlays,
    builder: (context, entries, child) => Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        for (final entry in entries)
          Positioned.fill(
            key: ValueKey(entry.componentId),
            child: Padding(
              padding: systemBarOverlayInsets(context),
              child: Material(
                type: MaterialType.transparency,
                child: _buildScreen(entry.name, entry.componentId, const {}),
              ),
            ),
          ),
      ],
    ),
  );
}

/// 显示覆盖层 [name]，下一帧触发它的「显示」回调。导航器未就绪时忽略。
void _showOverlay(String name, String id) {
  if (_nav == null) return;
  _overlays.value = List.unmodifiable([
    ..._overlays.value,
    NavigationOverlayEntry(id, name),
  ]);
  requestLayoutFrame(() {
    if (!_overlays.value.any((entry) => entry.componentId == id)) return;
    _emit(_appearHandlers, id);
  });
}

/// 当前根栈中仍活跃的页面，按推入顺序。
List<Route<dynamic>> get _activePages => _routes.values.where((route) {
  final args = route.settings.arguments;
  return route.isActive && args is _RouteArgs && args.stackId == _stackId;
}).toList();

/// 根栈中首页之上是否还有页面（桌面标题栏的返回按钮据此决定是否先关闭页面）。
bool get canPopAppPage => _activePages.length > 1;

/// 当前根栈 id；首页推入前为 null。
String? get currentStackId => _stackId;

/// [source]（页面 componentId 或栈 id）是否位于当前根栈；属于覆盖层时返回 false，找不到时抛错。
bool _hasStack(String? source) {
  if (_overlays.value.any((entry) => entry.componentId == source)) return false;
  final route = _routes[source];
  if ((source != null && source == _stackId) ||
      (route != null && _activePages.contains(route)))
    return true;
  throw LegacyError('Failed to execute stack command. Stack $source not found.');
}

/// 在 [source] 所在栈上推入 [route]，等推入转场结束后返回页面 id；栈不可用时返回永不完成的 Future。
Future<String> _pushOnStack(String? source, Route<void> route) async {
  if (!_hasStack(source)) return Completer<String>().future;
  unawaited(_push(route));
  final transition = route as TransitionRoute<void>;
  final animation = transition.animation;
  if (animation != null && animation.status != AnimationStatus.completed) {
    final ready = Completer<void>();
    late AnimationStatusListener listener;
    listener = (status) {
      if (status != AnimationStatus.completed &&
          status != AnimationStatus.dismissed)
        return;
      animation.removeStatusListener(listener);
      ready.complete();
    };
    animation.addStatusListener(listener);
    await ready.future;
  }
  return _idOf(route)!;
}

Future<T?> _push<T>(Route<T> route) {
  final nav = _nav;
  if (nav == null) return Future.value(null);
  final id = _idOf(route);
  if (id != null) _routes[id] = route;
  return nav.push(route);
}

/// 把首页设为根页面（对应 RN 的 Navigation.setRoot）：新建根栈并清空原有路由。返回新栈 id。
Future<String> pushHomeScreen() async {
  final nav = _nav;
  if (nav == null) throw Exception('Navigator not ready');
  _stackId = _genId('stack');
  final id = _genId(homeScreen);
  final route = PageRouteBuilder<void>(
    settings: RouteSettings(
      name: homeScreen,
      arguments: _RouteArgs(id),
    ),
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (context, a, s) =>
        _screenRoot(context, _buildScreen(homeScreen, id, const {})),
  );
  _routes[id] = route;
  unawaited(nav.pushAndRemoveUntil(route, (_) => false));
  return _stackId!;
}

/// 推入播放详情页。iOS 上作为全屏模态从底部推入（对应 Apple Music 的「正在播放」），可下滑关闭；
/// 封面仍是 Hero 共享元素（tag 为 'playDetail_pic'）。[skipAnimation] 为 true 时无动画。
void pushPlayDetailScreen([String? componentId, bool skipAnimation = false]) {
  requestAnimationFrame(() {
    final id = _genId(playDetailScreen);
    unawaited(
      _pushOnStack(
        componentId,
        _pageRoute<void>(
          playDetailScreen,
          id,
          const {},
          modal: true,
          swipeToDismiss: true,
          duration: skipAnimation ? Duration.zero : IosMotion.page,
        ),
      ),
    );
  });
}

/// 推入歌单详情页（iOS：右侧推入 + 边缘返回）。[info] 为歌单信息（id/name/source/img/desc/author/play_count 等）；
/// 共享元素 Hero tag 为 'songlistDetail_pic_from_${info['id']}'。
void pushSonglistDetailScreen(String? componentId, Map<String, dynamic> info) {
  requestAnimationFrame(() {
    final id = _genId(songlistDetailScreen);
    unawaited(
      _pushOnStack(
        componentId,
        _pageRoute<void>(songlistDetailScreen, id, {'info': info}),
      ),
    );
  });
}

/// 从任意位置（播放详情、列表菜单、桌面播放条等）在根栈上打开歌单详情页，例如歌手页。根栈未建立时忽略。
void pushSonglistDetailScreenFor(Map<String, dynamic> info) {
  final stack = _stackId;
  if (stack == null) return;
  pushSonglistDetailScreen(stack, info);
}

/// 推入评论页；[musicInfo] 可省略，此时 Comment 页面自行读取 playerState.playMusicInfo。
void pushCommentScreen([String? componentId, Map<String, dynamic>? musicInfo]) {
  requestAnimationFrame(() {
    final id = _genId(commentScreen);
    unawaited(
      _pushOnStack(
        componentId,
        _pageRoute<void>(commentScreen, id, {'musicInfo': musicInfo}),
      ),
    );
  });
}

/// 从任意列表（首页、歌单详情、搜索结果等）打开指定歌曲的评论页；以根栈为来源推入，不依赖调用方页面的 componentId。
void pushCommentScreenFor(Map<String, dynamic> musicInfo) {
  final stack = _stackId;
  if (stack == null) return;
  pushCommentScreen(stack, musicInfo);
}

/// 在 [componentId] 所在栈上推入页面 [name]；栈不存在时什么也不做。返回的 Future 在页面出栈后完成。
Future<void> _pushPage(String? componentId, String name, [Map<String, dynamic> props = const {}, bool modal = false]) {
  if (!_hasStack(componentId)) return Future.value();
  final id = _genId(name);
  return _push<void>(_pageRoute<void>(name, id, props, modal: modal)).then((_) {});
}

/// 自定义源脚本开发文档页。
Future<void> pushUserApiDocScreen([String? componentId]) => _pushPage(componentId, userApiDocScreen);

/// 主题设置页：[dark] 表示按深色一侧渲染与预览。
Future<void> pushThemeConfigScreen(String? componentId, String themeId, bool dark) =>
    _pushPage(componentId, themeConfigScreen, {'themeId': themeId, 'dark': dark});

/// 主题脚本代码查看页。
Future<void> pushThemeScriptViewScreen(String? componentId, String themeId) =>
    _pushPage(componentId, themeScriptViewScreen, {'themeId': themeId});

/// 自定义源脚本代码查看页。
Future<void> pushUserApiScriptViewScreen(String? componentId, String apiId) =>
    _pushPage(componentId, userApiScriptViewScreen, {'apiId': apiId});

/// 单一种类的源管理页：[kind] 取 SourceKind.id（platform / music / audio / theme / equalizer）。
Future<void> pushSourceManageScreen(String? componentId, String kind) =>
    _pushPage(componentId, sourceManageScreen, {'kind': kind});

/// 均衡器脚本代码查看页。
Future<void> pushEqualizerScriptViewScreen(String? componentId, String id) =>
    _pushPage(componentId, equalizerScriptViewScreen, {'id': id});

/// 均衡器页。
Future<void> pushEqualizerScreen([String? componentId]) => _pushPage(componentId, equalizerScreen);

/// 「查看日志」页。
Future<void> pushLogViewerScreen([String? componentId]) => _pushPage(componentId, logViewerScreen);

/// 「许可协议」页。
Future<void> pushLicenseScreen([String? componentId]) => _pushPage(componentId, licenseScreen);

/// 主题脚本开发文档页。
Future<void> pushThemeScriptDocScreen([String? componentId]) => _pushPage(componentId, themeScriptDocScreen);

/// 首次启动的源仓库引导：作为全屏模态从底部推入，不启用边缘返回。
Future<void> pushSourceRepoGuideScreen([String? componentId]) => _pushPage(componentId, sourceRepoGuideScreen, const {}, true);

/// 关闭覆盖层 [compId]；它不是已登记的覆盖层（例如传入了页面 id）时抛错。
Future<String> dismissOverlay(String compId) async {
  if (!_overlays.value.any((entry) => entry.componentId == compId)) {
    throw LegacyError(
      'Could not dismiss Overlay. Overlay with id $compId was not found.',
    );
  }
  _overlays.value = List.unmodifiable(
    _overlays.value.where((entry) => entry.componentId != compId),
  );
  _appearHandlers.remove(compId);
  return compId;
}

/// 显式的默认返回请求（绕过硬件返回键订阅）：根栈有多页时弹出栈顶，已在根页面时交给平台执行默认返回（退到后台）。
/// 覆盖层不在根栈中，不会消费这个请求。
Future<void> invokeDefaultBackPressHandler() async {
  if (_activePages.length > 1) {
    await _popStackTop();
    return;
  }
  await SystemNavigator.pop();
}

/// 弹出根栈栈顶页面并等待其退出转场结束，返回该页 id；转场进行中或手势进行中时不弹出。
Future<String> _popStackTop() async {
  final pages = _activePages;
  if (pages.length < 2) throw const LegacyError('Nothing to pop');
  final route = pages.last;
  final id = _idOf(route)!;
  // 转场中再次点返回（连点，或边滑边点）时不再多退一页。
  if (_transitionBusy(route) || route.navigator!.userGestureInProgress) return id;
  route.navigator!.pop();
  if (route is TransitionRoute<dynamic>) await route.completed;
  return id;
}

/// 按 [compId] 定位所属栈并弹出栈顶；不在根栈中时返回永不完成的 Future。
Future<String> pop([String? compId]) async {
  if (!_hasStack(compId)) return Completer<String>().future;
  return _popStackTop();
}

String? _versionModalId;
/// 显示版本更新弹窗（覆盖层）。
void showVersionModal() {
  final id = _versionModalId = _genId(versionModal);
  _showOverlay(versionModal, id);
}

/// 关闭版本更新弹窗，由 core/version.dart 的 hideModal 调用。
void dismissVersionModal() {
  final id = _versionModalId;
  if (id == null) return;
  _versionModalId = null;
  unawaited(dismissOverlay(id));
}

/// 显示同步模式选择弹窗（覆盖层）。
void showSyncModeModal() {
  final id = _genId(syncModeModal);
  _showOverlay(syncModeModal, id);
}

/// 订阅「模态关闭」事件（对应原 RN 的 ModalDismissed），返回取消订阅函数。
/// 普通页面出栈和覆盖层移除都不会触发它；当前应用没有 showModal 入口，也不从 NavigatorObserver 合成该事件。
void Function() onModalDismissed(String id, void Function() handler) {
  (_dismissHandlers[id] ??= []).add(handler);
  return () => _dismissHandlers[id]?.remove(handler);
}

/// 订阅页面显示事件（对应 useNavigationComponentDidAppear）：推入完成或上层页面关闭后回调。返回取消订阅函数。
void Function() onNavigationComponentDidAppear(
  String componentId,
  void Function() callback,
) {
  (_appearHandlers[componentId] ??= []).add(callback);
  return () => _appearHandlers[componentId]?.remove(callback);
}

bool _launched = false;
final List<void Function()> _launchHandlers = [];

/// 启动回调按登记顺序逐个送达；若 Activity 刚重建、新界面尚未布局，推迟到下一帧再送。
/// 每个回调在登记时所在的 Zone 中执行，抛出的异常交给该 Zone 处理，不影响后续回调。
class _LaunchDelivery {
  final void Function() callback;
  final Zone zone;
  bool ready = false;
  _LaunchDelivery(this.callback) : zone = Zone.current;
}

final List<_LaunchDelivery> _pendingLaunchDeliveries = [];
bool _launchFramePending = false;

void _deliverLaunchCallback(_LaunchDelivery delivery) {
  delivery.ready = true;
  if (_pendingLaunchDeliveries.isEmpty ||
      !identical(_pendingLaunchDeliveries.first, delivery))
    return;
  if (_mountedActivityViewRevision != activityViewRevision.value) {
    if (!_launchFramePending) {
      _launchFramePending = true;
      requestLayoutFrame(() {
        _launchFramePending = false;
        delivery.zone.scheduleMicrotask(() => _deliverLaunchCallback(delivery));
      });
    }
    return;
  }
  _pendingLaunchDeliveries.removeAt(0);
  try {
    delivery.callback();
  } catch (error, stack) {
    Zone.current.handleUncaughtError(error, stack);
  } finally {
    if (_pendingLaunchDeliveries.isNotEmpty) {
      final next = _pendingLaunchDeliveries.first;
      if (next.ready) {
        next.zone.scheduleMicrotask(() => _deliverLaunchCallback(next));
      }
    }
  }
}

void _queueLaunchCallback(void Function() callback) {
  final delivery = _LaunchDelivery(callback);
  _pendingLaunchDeliveries.add(delivery);
  scheduleMicrotask(() => _deliverLaunchCallback(delivery));
}

/// 监听应用启动（对应 registerAppLaunchedListener）：首帧布局后触发；Android 还要等原生 Activity 就绪。
void listenLaunchEvent({NativeAppState? appState}) {
  requestLayoutFrame(() {
    void launch() {
      _launched = true;
      _queueLaunchCallback(() {
        for (var index = 0; index < _launchHandlers.length; index++) {
          _launchHandlers[index]();
        }
      });
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      (appState ?? nativeAppState).onActivityLaunch(launch);
    } else {
      launch();
    }
  });
}

/// 登记启动回调；应用已启动时也会（异步）补发一次。
void onAppLaunched(void Function() handler) {
  _launchHandlers.add(handler);
  if (_launched) _queueLaunchCallback(handler);
}

/// 导航初始化（对应原 navigation/index.ts 的 init）：注册页面，应用启动后执行 [callback]。
void init(FutureOr<void> Function() callback) {
  registerScreens();
  onAppLaunched(() {
    // ignore: avoid_print
    print('Register app launched listener');
    callback();
  });
}

/// 下载与上传列表（收藏页右上角入口）；[tab] 为 'downloads' 或 'uploads'。
Future<void> pushDownloadsScreen(String? componentId, [String? tab]) => _pushPage(componentId, downloadsScreen, {'tab': ?tab});

/// 本地音乐歌曲列表；[folderPath] 为 null 时列出全部歌曲。
Future<void> pushLocalMusicScreen(String? componentId, [String? folderPath]) =>
    _pushPage(componentId, localMusicScreen, {'folderPath': ?folderPath});

/// 根栈上是否有本地音乐页，PC 侧边栏据此高亮「本地音乐」。
bool get localMusicScreenActive => _activePages.any((r) => r.settings.name == localMusicScreen);

/// PC 侧边栏点「本地音乐」：已打开时关掉它之上的页面，否则回到首页后推入本地音乐页。
/// 返回的 Future 在本地音乐页出栈后完成（已打开时立即完成）。
Future<void> showLocalMusicScreen(String? componentId) async {
  final pages = _activePages;
  final i = pages.lastIndexWhere((r) => r.settings.name == localMusicScreen);
  if (i >= 0) {
    final local = pages[i];
    local.navigator?.popUntil((r) => r == local);
    return;
  }
  await popToHomeScreen();
  await pushLocalMusicScreen(componentId);
}

/// 回到首页：关掉首页之上推入的所有页面（网盘、下载、本地音乐等），PC 侧边栏切换分区时使用。
Future<void> popToHomeScreen() async {
  final pages = _activePages;
  if (pages.length < 2) return;
  final home = pages.first;
  home.navigator?.popUntil((r) => r == home);
}

/// 网盘：添加网盘（选择网盘类型）。
Future<void> pushCloudAddScreen(String? componentId) => _pushPage(componentId, cloudAddScreen);

/// 网盘：登录页（网页登录 / 扫码 / 服务器连接）。
Future<void> pushCloudLoginScreen(String? componentId, String providerId) =>
    _pushPage(componentId, cloudLoginScreen, {'providerId': providerId});

/// 网盘：浏览账号中的文件夹；[folderId] 为 null 时打开根目录。
Future<void> pushCloudBrowserScreen(String? componentId, String accountId, {String? folderId, String? folderName}) =>
    _pushPage(componentId, cloudBrowserScreen, {'accountId': accountId, 'folderId': folderId, 'folderName': folderName});
