import 'dart:ui';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/widgets.dart' show WidgetsBinding;

import 'native_modules/utils.dart' as native;

typedef SizeHandler = void Function(Size size);

class WindowSizeTools {
  Size size = Size.zero;
  /// A headless Flutter view has no window metrics yet. RN obtains these
  /// values from Android resources even before an Activity is attached.
  ({double density, double fontScale})? startupPixelMetrics;
  final List<SizeHandler> listeners = [];
  Size getSize() => size;
  void Function() onSizeChanged(SizeHandler handler) {
    listeners.add(handler);
    return () => listeners.remove(handler);
  }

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

  void setWindowSize(double width, double height) {
    size = Size(width.roundToDouble(), height.roundToDouble());
    for (final h in [...listeners]) {
      h(size);
    }
  }
}

final windowSizeTools = WindowSizeTools();
