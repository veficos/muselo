import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show OneSequenceGestureRecognizer;
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../utils/pixel_ratio.dart';
import '../../utils/platform_features.dart';

/// 系统音频输出选择按钮（AirPlay、蓝牙耳机、扬声器），嵌入 iOS 原生 AVRoutePickerView。
///
/// 依据 HIG（playing audio › Best practices）：应允许用户改选音频输出设备，并优先使用系统控件。
/// 原生视图自带无障碍名称（「AirPlay」）和系统路由菜单，所以这里不再包 Semantics，避免重复朗读。
/// 平台不支持时（非 iOS）不显示。
class RoutePickerButton extends StatelessWidget {
  /// 视觉尺寸（pt，经 scaleSizeW 缩放），与相邻图标按钮保持一致。
  final double size;

  /// 未连接外部设备时的图标色。
  final Color color;

  /// 正在输出到外部设备（如 AirPlay 音箱）时的图标色。
  final Color activeColor;

  const RoutePickerButton({super.key, required this.color, required this.activeColor, this.size = 36});

  @override
  Widget build(BuildContext context) {
    if (!supportsRoutePicker) return const SizedBox.shrink();
    final d = scaleSizeW(size);
    return Padding(
      padding: EdgeInsetsDirectional.only(start: scaleSizeW(5)),
      child: SizedBox.square(
        dimension: d,
        child: UiKitView(
          viewType: 'muselo/routePicker',
          // 颜色是创建参数，原生视图不会自动更新；主题色变化时换 key 重建视图，让图标色跟上。
          key: ValueKey(Object.hash(color.toARGB32(), activeColor.toARGB32())),
          creationParams: {'tint': color.toARGB32(), 'activeTint': activeColor.toARGB32()},
          creationParamsCodec: const StandardMessageCodec(),
          hitTestBehavior: PlatformViewHitTestBehavior.opaque,
          gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        ),
      ),
    );
  }
}
