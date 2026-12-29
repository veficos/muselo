import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import '../core/common.dart' show releaseDesktopResources;
import '../store/setting/state.dart';
import '../utils/platform_features.dart';
import 'tray.dart';
import 'win32_exit.dart';

/// 桌面窗口管理：系统标题栏隐藏后由应用自绘标题栏（见 desktop/shell/title_bar.dart），这里负责窗口操作
/// （拖动、最小化、最大化、关闭、全屏）、托盘隐藏 / 恢复、窗口状态通知、退出流程，以及记住上次的窗口位置与大小。
///
/// 各平台隐藏标题栏的方式不同：
/// - Windows：window_manager 的 TitleBarStyle.hidden，保留系统边框阴影和边缘拖动调整大小；
/// - Linux：原生 runner 给 GtkWindow 设一个空的 titlebar，GTK 仍绘制客户端装饰的阴影与可调整大小的边缘；
/// - macOS：原生 runner 使用透明标题栏 + 全尺寸内容 + 统一工具栏，系统红绿灯按钮保留在左上角。
class DesktopWindow with WindowListener {
  DesktopWindow._();
  static final DesktopWindow instance = DesktopWindow._();

  /// 最小窗口尺寸：侧边栏收成图标栏后，内容区仍能放下双栏页面（排行榜、设置）。
  static const Size minimumSize = Size(760, 540);

  /// 窗口当前是否最大化 / 全屏，供标题栏按钮等监听。
  final ValueNotifier<bool> maximized = ValueNotifier(false);
  final ValueNotifier<bool> fullScreen = ValueNotifier(false);

  /// 窗口是否为活动窗口（接收键盘输入）。非活动时标题栏按钮与强调色变灰，与系统窗口一致。
  final ValueNotifier<bool> focused = ValueNotifier(true);

  bool _ready = false;
  bool _quitting = false;
  Timer? _saveTimer;

  /// 初始化窗口（仅桌面平台、只执行一次）：隐藏标题栏、设置最小尺寸、拦截关闭、恢复上次的位置与大小。
  Future<void> init() async {
    if (!isDesktopPlatform || _ready) return;
    await windowManager.ensureInitialized();
    // Windows 插件的任务栏接口（ITaskbarList3）只在 waitUntilReadyToShow 中创建；不调用时它是空指针，
    // 藏到托盘时 setSkipTaskbar 会让进程直接崩溃（点任务栏图标最小化、点最小化按钮都会触发）。
    // 不带参数调用只会创建这个接口；启动时窗口尚未最大化 / 最小化，其余检查不会改变窗口。
    if (isWindowsPlatform) await windowManager.waitUntilReadyToShow();
    if (isWindowsPlatform) {
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: false);
    }
    await windowManager.setMinimumSize(minimumSize);
    // 关闭按钮、Alt+F4、⌘W 都先交给 onWindowClose，按设置决定最小化还是退出。
    await windowManager.setPreventClose(true);
    await _restore();
    maximized.value = await windowManager.isMaximized();
    fullScreen.value = await windowManager.isFullScreen();
    windowManager.addListener(this);
    _ready = true;
  }

  // —— 窗口操作 ——

  void startDragging() {
    if (_ready) unawaited(windowManager.startDragging());
  }

  /// 最小化：有托盘图标时（Windows、有托盘宿主的 Linux）藏到托盘，任务栏中不再显示 Muselo；
  /// 否则照常最小化到任务栏 / 程序坞。
  void minimize() {
    if (!_ready) return;
    unawaited(DesktopTray.instance.available ? hideToTray() : windowManager.minimize());
  }

  bool _inTray = false;

  /// 窗口是否已藏到托盘。
  bool get inTray => _inTray;

  /// 藏到托盘 / 从托盘恢复的操作串行执行：连点任务栏或托盘图标时，若上一次隐藏还没做完就开始显示，
  /// 原生端的任务栏按钮增删与窗口显示隐藏会交错出错。单次失败只打印日志，不影响后续操作。
  Future<void> _trayOps = Future.value();
  Future<void> _serialTrayOp(Future<void> Function() op) {
    final next = _trayOps.then((_) => op()).catchError((Object err) => debugPrint('tray window op failed: $err'));
    _trayOps = next;
    return next;
  }

  /// 藏到托盘：隐藏窗口并从任务栏移除，音乐继续播放。
  Future<void> hideToTray() {
    if (!_ready || _inTray || _quitting) return Future.value();
    _inTray = true;
    unawaited(DesktopTray.instance.refreshMenu());
    return _serialTrayOp(() async {
      if (!_inTray || _quitting) return; // 排队期间已被恢复，或正在退出。
      await windowManager.setSkipTaskbar(true);
      await windowManager.hide();
    });
  }

  /// 从托盘恢复并聚焦窗口（单击托盘图标、托盘菜单「显示 Muselo」、再次启动应用时）。
  Future<void> showFromTray() {
    if (!_ready || _quitting) return Future.value();
    _inTray = false;
    return _serialTrayOp(() async {
      if (_inTray || _quitting) return; // 排队期间又被藏回托盘，或正在退出。
      await windowManager.setSkipTaskbar(false);
      await windowManager.show();
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.focus();
    });
  }

  Future<void> toggleMaximize() async {
    if (!_ready) return;
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  Future<void> toggleFullScreen() async {
    if (!_ready) return;
    await windowManager.setFullScreen(!await windowManager.isFullScreen());
  }

  /// 右键标题栏：弹出系统窗口菜单（还原、移动、大小、最小化、最大化、关闭）。
  void popUpWindowMenu() {
    if (_ready) unawaited(windowManager.popUpWindowMenu());
  }

  /// 请求关闭窗口；实际行为由 [onWindowClose] 按设置决定。
  void close() {
    if (_ready) unawaited(windowManager.close());
  }

  /// 关闭窗口时是否只最小化而不退出：读设置 desktop.closeAction；未设置时按平台习惯——
  /// macOS 关窗口不退出，Windows / Linux 关窗口即退出。
  static bool get closeMinimizes {
    final action = settingState.setting['desktop.closeAction'];
    if (action == 'minimize') return true;
    if (action == 'exit') return false;
    return isMacOSPlatform;
  }

  @override
  void onWindowClose() {
    unawaited(_handleClose());
  }

  Future<void> _handleClose() async {
    // 已在退出中直接返回：Linux 上 destroy 经 gtk_window_close 会再发一次 close 事件，
    // 再次进入退出流程会对已销毁的窗口调用 isMinimized / destroy。
    if (_quitting) return;
    if (closeMinimizes) {
      // macOS：隐藏窗口，点程序坞图标再打开（AppDelegate.applicationShouldHandleReopen）；
      // Windows / Linux：藏到托盘（没有托盘时最小化到任务栏），音乐继续播放。
      if (isMacOSPlatform) {
        await windowManager.hide();
      } else {
        minimize();
      }
      return;
    }
    await quit();
  }

  /// 退出应用（关闭按钮、定时退出都走这里，只执行一次）：保存窗口位置与大小，立即隐藏窗口，
  /// 释放原生资源（最多等 4 秒），最后销毁窗口结束进程。
  /// Windows 只收起歌词窗、保存设置（最多等 2 秒）就直接 TerminateProcess，不等引擎与 DLL 卸载，避免关闭后鼠标长时间转圈。
  Future<void> quit() async {
    if (_quitting) return;
    _quitting = true;
    _saveTimer?.cancel();
    try {
      await _save();
    } catch (_) {}
    // 释放播放器可能要一两秒，先隐藏窗口，让用户点了关闭就立刻看到窗口消失。
    try {
      await windowManager.hide();
    } catch (_) {}
    await DesktopTray.instance.destroy();
    try {
      // Windows 随后直接结束进程，播放器不必先释放（进程结束声音即停），只需等歌词窗隐藏与设置落盘。
      await releaseDesktopResources(player: !isWindowsPlatform).timeout(Duration(seconds: isWindowsPlatform ? 2 : 4));
    } catch (err) {
      debugPrint('release before exit failed: $err');
    }
    if (isMacOSPlatform) exit(0);
    // Windows：不等引擎关闭与 DLL 卸载（可能拖几秒或卡住，期间鼠标转圈），直接结束进程。
    if (isWindowsPlatform) {
      if (terminateCurrentProcess()) return;
      // 结束进程失败时走常规流程：先释放播放器再关引擎（带着运行中的 mpv 关引擎会在退出时崩溃）。
      try {
        await releaseDesktopResources().timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    // 兜底：窗口销毁后进程通常随即结束；若原生端卡住没结束，2 秒后强制退出。
    Timer(const Duration(seconds: 2), () => exit(0));
    try {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (_) {
      exit(0);
    }
  }

  // —— 窗口状态 ——

  @override
  void onWindowMaximize() {
    maximized.value = true;
    _scheduleSave();
  }

  @override
  void onWindowUnmaximize() {
    maximized.value = false;
    _scheduleSave();
  }

  /// 系统发起的最小化（任务栏按钮、Win+↓、窗口菜单）也藏到托盘。
  @override
  void onWindowMinimize() {
    if (DesktopTray.instance.available && !_inTray && !_quitting) unawaited(hideToTray());
  }

  @override
  void onWindowEnterFullScreen() => fullScreen.value = true;

  @override
  void onWindowLeaveFullScreen() => fullScreen.value = false;

  @override
  void onWindowFocus() => focused.value = true;

  @override
  void onWindowBlur() => focused.value = false;

  // Windows / macOS 在拖动结束时发 resized / moved；Linux 只发拖动过程中的 resize / move。保存统一做了防抖。
  @override
  void onWindowResized() => _scheduleSave();

  @override
  void onWindowMoved() => _scheduleSave();

  @override
  void onWindowResize() => _scheduleSave();

  @override
  void onWindowMove() => _scheduleSave();

  // —— 记住窗口位置（应用支持目录下的 window_state.json） ——

  Future<File> _stateFile() async => File('${(await getApplicationSupportDirectory()).path}/window_state.json');

  /// 恢复上次的窗口大小、位置和最大化状态；尺寸小于 [minimumSize] 的记录忽略。
  Future<void> _restore() async {
    try {
      final file = await _stateFile();
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString());
      if (data is! Map) return;
      double? n(String key) => (data[key] as num?)?.toDouble();
      final w = n('width'), h = n('height'), x = n('x'), y = n('y');
      if (w != null && h != null && w >= minimumSize.width && h >= minimumSize.height) {
        final rect = x != null && y != null ? Rect.fromLTWH(x, y, w, h) : null;
        // 上次所在的显示器已拔掉时只恢复大小、窗口居中，免得窗口落在屏幕外。
        if (rect != null && await _onSomeDisplay(rect)) {
          await windowManager.setBounds(rect);
        } else {
          await windowManager.setSize(Size(w, h));
          await windowManager.center();
        }
      }
      if (data['maximized'] == true) await windowManager.maximize();
    } catch (err) {
      debugPrint('restore window state failed: $err');
    }
  }

  /// [rect] 是否还在某个显示器的可见区域内。
  Future<bool> _onSomeDisplay(Rect rect) async {
    try {
      final displays = await screenRetriever.getAllDisplays();
      // 标题栏中段至少有一块落在某个显示器上，用户才能把窗口拖回来。
      final grip = Rect.fromLTWH(rect.left + rect.width / 4, rect.top, rect.width / 2, 40);
      for (final d in displays) {
        final origin = d.visiblePosition ?? Offset.zero;
        final size = d.visibleSize ?? d.size;
        if ((origin & size).overlaps(grip)) return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 防抖 600ms 后保存窗口状态。
  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () => unawaited(_save()));
  }

  /// 保存窗口状态；最小化或全屏时不保存。
  Future<void> _save() async {
    try {
      if (await windowManager.isMinimized() || await windowManager.isFullScreen()) return;
      final isMax = await windowManager.isMaximized();
      final file = await _stateFile();
      Map<String, dynamic> data = {};
      if (await file.exists()) {
        final old = jsonDecode(await file.readAsString());
        if (old is Map<String, dynamic>) data = old;
      }
      // 最大化时只记标记，保留还原后的大小与位置。
      if (!isMax) {
        final b = await windowManager.getBounds();
        data.addAll({'x': b.left, 'y': b.top, 'width': b.width, 'height': b.height});
      }
      data['maximized'] = isMax;
      await file.writeAsString(jsonEncode(data));
    } catch (err) {
      debugPrint('save window state failed: $err');
    }
  }
}
