import 'dart:ui';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/widgets.dart' show WidgetsBinding;

import 'native_modules/utils.dart' as native;

typedef SizeHandler = void Function(Size size);

/// 记录应用窗口的逻辑尺寸（dp），并在尺寸变化时通知监听者。全局单例为 [windowSizeTools]。
class WindowSizeTools {
  Size size = Size.zero;
  /// Android 启动早期（尚未挂上 Activity、Flutter view 还没有窗口度量）时，从原生资源读到的
  /// density 与 fontScale；能直接拿到窗口度量时为 null。
  ({double density, double fontScale})? startupPixelMetrics;
  final List<SizeHandler> listeners = [];
  Size getSize() => size;
  /// 注册尺寸监听，返回取消注册的函数。
  void Function() onSizeChanged(SizeHandler handler) {
    listeners.add(handler);
    return () => listeners.remove(handler);
  }

  /// 初始化 [size]。
  ///
  /// 优先用原生返回的窗口帧；拿不到时退回 Flutter view 的物理尺寸，Android 上若仍为 0 则读原生布局快照
  /// 并填充 [startupPixelMetrics]。回退路径下高度会加上状态栏高度。返回值是原生帧换算出的尺寸，
  /// 宽度为 0 表示走了回退路径。
  Future<Size> init({bool useStartupFrame = false}) async {
    startupPixelMetrics = null;
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final view = dispatcher.implicitView ?? dispatcher.views.first;
    final frame = await native.getWindowSize(startup: useStartupFrame);
    final measured = Size(frame.width, frame.height) / view.devicePixelRatio;
    if (measured.width != 0) {
      size = measured;
    } else {
      var window = view.physicalSize / view.devicePixelRatio;
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android &&
          window.width == 0) {
        final dimensions = (await native.getWindowLayoutSnapshot()).dimensions;
        final density = dimensions.density.toDouble();
        window = Size(dimensions.width.toDouble(), dimensions.height.toDouble()) / density;
        startupPixelMetrics = (density: density, fontScale: dimensions.fontScale.toDouble());
      }
      size = Size(
        window.width.roundToDouble(),
        window.height.roundToDouble() + await native.getStatusBarHeight(),
      );
    }
    return measured;
  }

  /// 更新尺寸（四舍五入到整数 dp）并同步通知所有监听者。
  void setWindowSize(double width, double height) {
    size = Size(width.roundToDouble(), height.roundToDouble());
    for (final h in [...listeners]) {
      h(size);
    }
  }
}

final windowSizeTools = WindowSizeTools();
