import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/theme.dart';
import '../theme/tokens/tokens.dart';
import '../utils/platform_features.dart';

/// 让 Flutter 自绘的最大化按钮支持 Windows 11 贴靠布局（Snap Layouts）。
///
/// 系统只在 WM_NCHITTEST 返回 HTMAXBUTTON 时弹出贴靠布局，所以这里把按钮矩形报给原生端（windows/runner/window_chrome.cpp），
/// 原生端在该矩形内返回 HTMAXBUTTON，悬停 / 按下 / 点按都由原生处理（点按经 WM_SYSCOMMAND 最大化或还原）。
///
/// 命中测试返回 HTMAXBUTTON 后，Flutter 收不到那块区域的鼠标消息，按钮自己的 MouseRegion 不会变色；
/// 因此原生端回传悬停 / 按下状态，由本组件在按钮下方垫一层对应底色（按钮未悬停时是透明底，垫层正好透出来）。
/// 键盘与读屏仍走按钮自身的点按回调。非 Windows 平台直接返回 [child]。
class WindowsSnapMaximizeRegion extends StatefulWidget {
  final Widget child;
  const WindowsSnapMaximizeRegion({super.key, required this.child});

  @override
  State<WindowsSnapMaximizeRegion> createState() => _WindowsSnapMaximizeRegionState();
}

const _channel = MethodChannel('com.muselo.app/windowChrome');

/// 原生回传的悬停 / 按下状态；窗口里只有一个最大化按钮，用全局值即可。
final ValueNotifier<(bool hover, bool pressed)> _nativeState = ValueNotifier((false, false));
bool _handlerInstalled = false;

void _ensureHandler() {
  if (_handlerInstalled) return;
  _handlerInstalled = true;
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'maximizeButtonState') {
      final args = call.arguments;
      if (args is Map) _nativeState.value = (args['hover'] == true, args['pressed'] == true);
    }
    return null;
  });
}

/// 上报按钮矩形（逻辑像素）与缩放比；[rect] 为 null 表示清除。
Future<void> _sendRect(Rect? rect, double scale) async {
  try {
    await _channel.invokeMethod('setMaximizeButtonRect', {
      'left': rect?.left ?? 0,
      'top': rect?.top ?? 0,
      'width': rect?.width ?? 0,
      'height': rect?.height ?? 0,
      'scale': scale,
    });
  } on MissingPluginException {
    // 测试环境或旧版 runner 没有原生端，按钮照常由 Flutter 处理。
  } on PlatformException {
    // 同上。
  }
}

class _WindowsSnapMaximizeRegionState extends State<WindowsSnapMaximizeRegion> {
  Rect? _sent;
  double _sentScale = 0;

  @override
  void initState() {
    super.initState();
    if (isWindowsPlatform) _ensureHandler();
  }

  /// 按钮绘制时发现位置、大小或缩放比变了（窗口缩放、全屏切换、布局变化）才重新上报。
  void _onPainted(Rect rect) {
    if (!mounted) return;
    final scale = View.of(context).devicePixelRatio;
    if (rect == _sent && scale == _sentScale) return;
    _sent = rect;
    _sentScale = scale;
    _sendRect(rect, scale);
  }

  @override
  void dispose() {
    // 按钮不在了（如进入全屏）时清掉原生矩形，否则那块区域会一直被当成最大化按钮。
    if (isWindowsPlatform && _sent != null) {
      _sendRect(null, 1);
      _nativeState.value = (false, false);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!isWindowsPlatform) return widget.child;
    final tokens = context.theme.tokens;
    return _PaintReporter(
      onPainted: _onPainted,
      child: ValueListenableBuilder<(bool, bool)>(
        valueListenable: _nativeState,
        builder: (context, state, child) {
          final (hover, pressed) = state;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: pressed ? tokens.pressHighlight : hover ? tokens.highlight : const Color(0x00000000),
            ),
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// 每次绘制时把自身在 Flutter 视图中的矩形（逻辑像素）交给回调；回调推迟到帧结束，避免在绘制过程中发消息。
class _PaintReporter extends SingleChildRenderObjectWidget {
  final ValueChanged<Rect> onPainted;
  const _PaintReporter({required this.onPainted, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPaintReporter(onPainted);

  @override
  void updateRenderObject(BuildContext context, _RenderPaintReporter renderObject) => renderObject.onPainted = onPainted;
}

class _RenderPaintReporter extends RenderProxyBox {
  ValueChanged<Rect> onPainted;
  _RenderPaintReporter(this.onPainted);

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (!hasSize) return;
    final rect = localToGlobal(Offset.zero) & size;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) onPainted(rect);
    });
  }
}
