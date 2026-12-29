import 'utils/system_proxy.dart';
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show MpvAudioKit;

import 'components/common/text_shadow.dart';
import 'components/common/modal_host.dart';
import 'config/global_data.dart';
import 'core/init/index.dart' as core_init;
import 'desktop/desktop_font.dart';
import 'theme/typography.dart' show platformDefaultFamily, setPlatformDefaultFamily;
import 'desktop/native_host.dart';
import 'lang/i18n.dart';
import 'navigation/navigation.dart' as navigation;
import 'navigation/navigator_key.dart';
import 'screens/comment/components/comment_image.dart' show initializeCommentImageMetrics;
import 'screens/comment/components/comment_floor.dart' show initializeCommentFloorMetrics;
import 'store/theme/state.dart';
import 'theme/theme.dart';
import 'theme/themes/index.dart';
import 'utils/boot_log.dart';
import 'utils/data.dart';
import 'utils/error_handle.dart';
import 'utils/fs.dart';
import 'utils/index.dart';
import 'desktop/shell/desktop_navigation.dart' show DesktopRouteObserver;
import 'desktop/shell/desktop_shell.dart';
import 'desktop/tray.dart' show DesktopTray;
import 'desktop/window.dart' show DesktopWindow;
import 'utils/log.dart' as log;
import 'utils/native_modules/utils.dart' show androidSdkInt, exitApp, initAndroidSdkInt;
import 'utils/native_modules/app_state.dart';
import 'utils/native_modules/accessibility_prefs.dart' show initAccessibilityPrefs;
import 'utils/pixel_ratio.dart';
import 'utils/platform_features.dart' show isDesktopPlatform;
import 'utils/portable_storage.dart' show initPortableStorage;
import 'utils/tools.dart' show tipDialog;
import 'utils/window_size_tools.dart';

/// 读取启动日志；读取本身失败时返回占位文字，避免错误弹窗里再抛异常。
String _tryGetBootLog() {
  try {
    return getBootLog();
  } catch (_) {
    return 'Get boot log failed.';
  }
}

/// 弹出初始化失败的提示，确认后退出应用。
Future<void> _showInitError(String message) async {
  await tipDialog(title: '初始化失败 (Init Failed)', message: message, btnText: 'Exit', bgClose: false);
  exitApp();
}

/// 应用入口：先完成运行前必须的初始化（平台通道、存储路径、窗口、字体、语言、主题、像素比），再 runApp；
/// 其余初始化在首个页面就绪后由 [core_init.init] 完成，然后推入首页。任一阶段失败都弹窗提示并退出。
Future<void> main() async {
  // 桌面版用 Dart 实现原生通道（见 desktop/native_host.dart），必须在任何绑定创建之前替换消息通道。
  if (isDesktopPlatform) DesktopFlutterBinding.ensureInitialized();
  WidgetsFlutterBinding.ensureInitialized();
  MpvAudioKit.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Color(0x00000000),
    systemNavigationBarColor: Color(0x00000000),
    systemNavigationBarDividerColor: Color(0x00000000),
    systemNavigationBarContrastEnforced: false,
  ));
  initErrorHandle();
  // ignore: avoid_print
  print('starting app...');

  Object? preInitError;
  StackTrace? preInitStack;
  try {
    if (defaultTargetPlatform == TargetPlatform.android) await nativeAppState.initialize();
    // Windows 绿色版：数据目录改到程序目录下，必须在任何文件读写之前完成。
    await initPortableStorage();
    // 桌面窗口要在读取窗口尺寸之前恢复上次的位置与大小（窗口在首帧后才显示，不会闪一下）。
    if (isDesktopPlatform) await DesktopWindow.instance.init();
    // 桌面三平台统一界面字体（随包附带），必须在任何文字排版之前加载。
    if (isDesktopPlatform && await loadDesktopFont()) setPlatformDefaultFamily(desktopFontFamily);
    final r = await Future.wait<dynamic>([getFontSize(), windowSizeTools.init(useStartupFrame: Platform.isAndroid).then((_) => windowSizeTools.getSize()), initFsPaths(),
      if (Platform.isAndroid) initAndroidSdkInt(),
      if (Platform.isAndroid) initSystemProxy(),
      // 系统「降低透明度」设置：玻璃材质据此退回不透明（iOS / macOS 有效，其余平台为空操作）。
      initAccessibilityPrefs()]);
    muselo.fontSize = r[0] as double;
    bootLog('Font size setting loaded.');
    await i18n.load();
    // 托盘菜单要用当前语言的文字，所以放在语言加载之后。
    if (isDesktopPlatform) unawaited(DesktopTray.instance.init());
    await initS2T();
    await loadThemes();
    initPixelRatio(startupWindow: r[1] as Size);
    initializeCommentImageMetrics();
    initializeCommentFloorMetrics();
  } catch (err, stack) {
    preInitError = err;
    preInitStack = stack;
  }

  navigation.listenLaunchEvent();
  runApp(const MuseloApp());

  if (preInitError != null) {
    navigation.onAppLaunched(() {
      _showInitError('Boot Log:\n\n$preInitError\n$preInitStack');
    });
    return;
  }

  var isInited = false;
  Future<void> Function()? handlePushedHomeScreen;

  Future<void> handleInit() async {
    if (isInited) return;
    unawaited(log.init());
    try {
      handlePushedHomeScreen = await core_init.init();
    } catch (err, stack) {
      unawaited(_showInitError('Boot Log:\n${_tryGetBootLog()}\n\n$err\n$stack'));
      return;
    }
    isInited = true;
  }

  navigation.init(() async {
    await handleInit();
    if (!isInited) return;
    try {
      await navigation.pushHomeScreen();
      unawaited(handlePushedHomeScreen?.call());
    } catch (err) {
      await tipDialog(title: 'Error', message: '$err', btnText: 'Exit', bgClose: false);
      exitApp();
    }
  });
}

/// 根组件：提供多语言与主题，桌面版用 [DesktopShell] 包住导航器。
/// Android activity 被回收重建时递增 activityViewRevision，整棵 MaterialApp 随之重建。
class MuseloApp extends StatefulWidget {
  final NativeAppState? appState;
  const MuseloApp({super.key, this.appState});
  @override
  State<MuseloApp> createState() => _MuseloAppState();
}

class _MuseloAppState extends State<MuseloApp> {
  late final void Function() _removeActivityRetired;
  @override
  void initState() {
    super.initState();
    initTextShadowListener();
    _removeActivityRetired = (widget.appState ?? nativeAppState)
        .addActivityRetiredListener(navigation.destroyActivityViews);
  }

  @override
  void dispose() {
    _removeActivityRetired();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return I18nScope(
      child: ThemeProvider(
        child: Builder(builder: (context) {
          final theme = context.theme;
          final primary = theme.color('c-primary');
          return ValueListenableBuilder<int>(
            valueListenable: navigation.activityViewRevision,
            builder: (context, revision, _) {
              WidgetsBinding.instance.addPostFrameCallback((_) => navigation.activityViewsMounted(revision));
              return MuseloModalHost(key: ValueKey(revision), child: MaterialApp(
            title: 'Muselo',
            debugShowCheckedModeBanner: false,
            scrollBehavior: const MuseloScrollBehavior(),
            navigatorKey: navigatorKey,
            navigatorObservers: [navigation.museloNavigatorObserver, if (isDesktopPlatform) DesktopRouteObserver()],
            // 桌面版：侧边栏与标题栏常驻在导航器外面，页面只占内容区。
            builder: (context, child) => isDesktopPlatform
                ? DesktopShell(child: navigation.NavigationOverlayHost(child: child!))
                : navigation.NavigationOverlayHost(child: child!),
            theme: ThemeData(
              useMaterial3: false,
              // 桌面版统一字体：没经过 MuseloText 的文字（Material 组件、普通 Text）也用同一字体。
              fontFamily: platformDefaultFamily,
              // Material 在桌面默认用 compact 密度，InputDecorator 会把输入文字往下推 4px（输入框里文字偏下）；
              // 各组件尺寸由自己决定，这里统一用标准密度。
              visualDensity: VisualDensity.standard,
              brightness: theme.isDark ? Brightness.dark : Brightness.light,
              primaryColor: primary,
              colorScheme: (theme.isDark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(primary: primary, secondary: primary),
              scaffoldBackgroundColor: theme.color('c-content-background'),
              canvasColor: theme.color('c-content-background'),
              // iOS 风格：不画 Material 水波纹与按压高亮，按压反馈由各组件自行绘制。
              splashFactory: NoSplash.splashFactory,
              highlightColor: Colors.transparent,
              hoverColor: Colors.transparent,
            ),
            home: ColoredBox(color: themeState.theme.isEmpty ? Colors.white : theme.color('c-content-background')),
          ));
            },
          );
        }),
      ),
    );
  }
}


/// 全局滚动行为：采用 iOS 手感，列表用橡皮筋回弹（BouncingScrollPhysics），回弹本身就是边界反馈，
/// 因此不再绘制 Android 的拉伸 / 辉光指示器。Windows / Linux 的鼠标滚轮到头即停。
/// 原 Android EdgeEffect 行为（API 31+ 拉伸，以下辉光）保留在 [android] 模式中，应用默认不启用。
class MuseloScrollBehavior extends MaterialScrollBehavior {
  const MuseloScrollBehavior({this.sdkInt, this.android = false});

  /// 覆盖 Android SDK 版本（测试用）；为 null 时读取 [androidSdkInt]。
  final int? sdkInt;

  /// 为 true 时恢复 Android EdgeEffect 行为，默认 false。
  final bool android;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => android
      ? super.getScrollPhysics(context)
      // Windows / Linux 用鼠标滚轮，到头即停（符合系统习惯）；macOS 触控板保留回弹。
      : isDesktopPlatform && defaultTargetPlatform != TargetPlatform.macOS
          ? const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics())
          : const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
      BuildContext context, Widget child, ScrollableDetails details) {
    if (!android) return child;
    if (getPlatform(context) == TargetPlatform.android &&
        (sdkInt ?? androidSdkInt) >= 31) {
      return StretchingOverscrollIndicator(
        axisDirection: details.direction,
        clipBehavior: details.decorationClipBehavior ?? Clip.hardEdge,
        child: child,
      );
    }
    return super.buildOverscrollIndicator(context, child, details);
  }
}
