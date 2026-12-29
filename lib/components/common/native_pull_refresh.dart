import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import '../../theme/theme.dart';
import '../ios/ios_theme.dart';

// 触发刷新所需的下拉距离（逻辑像素，已按 0.5 阻尼换算）。
const double _threshold = 64;

/// iOS 风格的下拉刷新：基于 [RefreshIndicator.noSpinner]，指示器换成 Cupertino 菊花。
/// 自己跟踪指针计算拉动进度：越过阈值时轻触觉反馈；Android 上菊花随进度逐瓣出现，
/// 且只有拉过阈值才真正执行 [onRefresh]。
class NativePullRefresh extends StatefulWidget {
  const NativePullRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.color,
    this.edgeOffset = 0,
  });
  final RefreshCallback onRefresh;
  final Widget child;

  /// 指示器颜色，为空时用次级文字色。
  final Color? color;
  /// 指示器距顶部的额外偏移（例如为透明导航栏让位）。
  final double edgeOffset;
  @override
  State<NativePullRefresh> createState() => _NativePullRefreshState();
}

class _NativePullRefreshState extends State<NativePullRefresh> {
  int? _pointer;
  double _start = 0;
  bool _passed = true;

  /// 拉动进度 0..1，只在 drag / armed 状态下有意义。
  final _progress = ValueNotifier<double>(0);
  RefreshIndicatorStatus? _status;

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _onStatus(RefreshIndicatorStatus? status) {
    if (!mounted || status == _status) return;
    setState(() => _status = status);
  }

  void _onMove(double dy) {
    // 扣掉 8px 起拉死区，再按 0.5 阻尼换算成拉动距离。
    final pulled = (dy - _start - 8) * .5;
    final passed = pulled > _threshold;
    if (passed && !_passed && _dragging) IosHaptics.light();
    _passed = passed;
    _progress.value = (pulled / _threshold).clamp(0.0, 1.0);
  }

  bool get _dragging => _status == RefreshIndicatorStatus.drag || _status == RefreshIndicatorStatus.armed;

  @override
  Widget build(BuildContext context) {
    final android = Theme.of(context).platform == TargetPlatform.android;
    final refreshing = _status == RefreshIndicatorStatus.snap || _status == RefreshIndicatorStatus.refresh;
    final visible = refreshing || _dragging;
    final color = widget.color ?? IosColors.secondaryLabel(context.theme);
    final indicator = RefreshIndicator.noSpinner(
      onStatusChange: _onStatus,
      onRefresh: () async {
        if (!android || _passed) await widget.onRefresh();
      },
      child: widget.child,
    );
    final stack = Stack(children: [
      indicator,
      Positioned(
        top: widget.edgeOffset + 14,
        left: 0,
        right: 0,
        child: IgnorePointer(
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: Center(
              child: refreshing
                  ? CupertinoActivityIndicator(radius: 11, color: color)
                  : ValueListenableBuilder<double>(
                      valueListenable: _progress,
                      builder: (context, p, _) => CupertinoActivityIndicator.partiallyRevealed(
                        radius: 11,
                        progress: android ? p : 1,
                        color: color,
                      ),
                    ),
            ),
          ),
        ),
      ),
    ]);
    return Listener(
      onPointerDown: (e) {
        if (_pointer != null) return;
        _pointer = e.pointer;
        _start = e.position.dy;
        _passed = false;
        _progress.value = 0;
      },
      onPointerMove: (e) {
        if (_pointer == e.pointer) _onMove(e.position.dy);
      },
      onPointerUp: (e) {
        if (_pointer == e.pointer) _pointer = null;
      },
      onPointerCancel: (e) {
        if (_pointer != e.pointer) return;
        _pointer = null;
        _passed = false;
      },
      child: stack,
    );
  }
}
