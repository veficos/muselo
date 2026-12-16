import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

import '../config/legacy_values.dart';
import '../core/common.dart';
import '../event/state_event.dart';
import '../store/common/state.dart';
import '../store/setting/state.dart';
import '../utils/window_size_tools.dart';
import '../utils/frame.dart';
import '../utils/native_modules/utils.dart' as native;
import '../utils/platform_features.dart';

final sizeViewTrace = <Map<String, Object?>>[];
void _traceSize(String kind, Map<String, Object?> data) {
  if (!kDebugMode) return;
  sizeViewTrace.add({'kind':kind,'timeUs':DateTime.now().microsecondsSinceEpoch,...data});
}

class SizeView extends StatefulWidget {
  const SizeView({super.key});
  @override
  State<SizeView> createState() => _SizeViewState();
}

class _SizeViewState extends State<SizeView> {
  ({
    Size size,
    double pixelRatio,
    TextScaler textScaler,
    double left,
    double top,
    double right,
    double bottom,
  })?
  _metrics;
  Object? _displayDimensions;
  bool _dimensionsChanged = true;
  double _windowHeight = 0;
  double _layoutHeight = 0;
  double _systemStatusBarHeight = 0;
  double _currentHeight = 0;
  late final Future<double> _statusBarHeight = native.getStatusBarHeight();

  /// iOS 的窗口始终铺满整屏（状态栏、刘海与灵动岛之下也是应用内容），窗口高度恒等于布局高度，
  /// 不能沿用 Android 按两者比较来判断是否避让，否则顶部内容会被刘海和灵动岛遮住。
  double _getStatusbarHeight() =>
      !isIosPlatform &&
          !legacyTruthy(settingState.setting['common.alwaysKeepStatusbarHeight']) &&
          double.parse(_windowHeight.toStringAsFixed(2)) >=
              double.parse(_layoutHeight.toStringAsFixed(2))
      ? 0
      : _systemStatusBarHeight;

  void _update() {
    final height = _getStatusbarHeight();
    if (_currentHeight != height) {
      _currentHeight = height;
      setStatusbarHeight(height);
    }
  }

  void _handleSettingUpdate(List<String> keys, Map<String, dynamic> _) {
    if (!keys.contains('common.alwaysKeepStatusbarHeight') ||
        _layoutHeight == 0) {
      return;
    }
    _update();
  }

  @override
  void initState() {
    super.initState();
    _currentHeight = commonState.statusbarHeight;
    stateEvent.on('configUpdated', _handleSettingUpdate);
  }

  @override
  void dispose() {
    stateEvent.off('configUpdated', _handleSettingUpdate);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = View.of(context).viewPadding;
        final metrics = (
          size: mq.size,
          pixelRatio: mq.devicePixelRatio,
          textScaler: mq.textScaler,
          left: padding.left,
          top: padding.top,
          right: padding.right,
          bottom: padding.bottom,
        );
        _traceSize('layout', {'size':[constraints.maxWidth,constraints.maxHeight],
          'media':[mq.size.width,mq.size.height],'view':[View.of(context).physicalSize.width,View.of(context).physicalSize.height],
          'padding':[padding.left,padding.top,padding.right,padding.bottom],
          'insetsBottom':View.of(context).viewInsets.bottom,'changedBefore':_dimensionsChanged,'newMetrics':_metrics!=metrics});
        final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
        final topInset = padding.top / mq.devicePixelRatio;
        if (!android && _metrics != metrics) {
          _metrics = metrics;
          _dimensionsChanged = true;
        }
        _metrics = metrics;
        if (android || _dimensionsChanged) {
          final size = constraints.biggest;
          requestLayoutFrame(() async {
            if (!mounted) return;
            ({double width, double height})? sampledFrame;
            if (android) {
              final snapshot = await native.getWindowLayoutSnapshot();
              final dimensions = snapshot.dimensions;
              sampledFrame = snapshot.frame;
              if (!mounted) return;
              if (_displayDimensions != dimensions) {
                _displayDimensions = dimensions;
                _dimensionsChanged = true;
              }
              _traceSize('display-dimensions', {'value':dimensions.toString(),'layout':[size.width,size.height], 'changed':_dimensionsChanged});
            }
            if (!_dimensionsChanged) return;
            _traceSize('query', {'layout':[size.width,size.height]});
            final frame = sampledFrame ?? await native.getWindowSize();
            // iOS 直接用顶部安全区：灵动岛机型比状态栏更高，横屏时为 0，旋转后随之更新。
            final statusBarHeight = isIosPlatform ? topInset : await _statusBarHeight;
            if (!mounted) return;
            _dimensionsChanged = false;
            _windowHeight = frame.height / mq.devicePixelRatio;
            _layoutHeight = size.height;
            _systemStatusBarHeight = statusBarHeight;
            _update();
            _traceSize('applied', {'layout':[size.width,size.height],'native':[frame.width,frame.height], 'status':_currentHeight});
            final cur = windowSizeTools.getSize();
            if (cur.width != size.width || cur.height != size.height) {
              windowSizeTools.setWindowSize(size.width, size.height);
            }
          });
        }
        return const SizedBox.expand();
      },
    );
  }
}
