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

/// 仅 debug 构建记录的尺寸变化轨迹（布局、原生查询、最终应用的值），供调试与测试检查窗口尺寸同步过程。
final sizeViewTrace = <Map<String, Object?>>[];
void _traceSize(String kind, Map<String, Object?> data) {
  if (!kDebugMode) return;
  sizeViewTrace.add({'kind':kind,'timeUs':DateTime.now().microsecondsSinceEpoch,...data});
}

/// 不可见的尺寸探针，铺满页面背景层，负责两件事：
///
/// 1. 计算应用需要避让的状态栏高度并写入公共状态（setStatusbarHeight）；
/// 2. 把当前布局尺寸同步给 windowSizeTools。
///
/// Android 每次布局都向原生取窗口快照，只有显示尺寸真的变化时才重新计算；其他平台在 MediaQuery 指标变化时重新计算。
/// 原生查询放在布局帧之后异步执行。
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
  /// Android 上一次取到的原生显示尺寸，用于判断是否真的发生了变化。
  Object? _displayDimensions;
  bool _dimensionsChanged = true;
  double _windowHeight = 0;
  double _layoutHeight = 0;
  double _systemStatusBarHeight = 0;
  double _currentHeight = 0;
  /// 原生状态栏高度只查询一次（iOS 不使用）。
  late final Future<double> _statusBarHeight = native.getStatusBarHeight();

  /// 计算需要避让的状态栏高度。
  ///
  /// iOS 的窗口始终铺满整屏（状态栏、刘海与灵动岛下方也是应用内容），窗口高度恒等于布局高度，
  /// 所以不能沿用 Android 比较两者的规则，否则顶部内容会被刘海和灵动岛遮住，iOS 始终返回系统值。
  /// 其他平台：未开启「始终保留状态栏高度」且窗口高度（保留两位小数）不小于布局高度时为 0。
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
            // iOS 直接使用顶部安全区：灵动岛机型比状态栏更高，横屏时为 0，旋转后随之更新。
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
