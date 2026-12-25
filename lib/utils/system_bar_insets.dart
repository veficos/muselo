import 'dart:math' as math;

import 'dart:ui' show FlutterView;

import 'package:flutter/widgets.dart';

/// Full (keyboard hidden) physical height last seen for each view width.
/// `FlutterView.display.size` is (-1, -1) on the target devices, so the
/// un-resized height is learned from the metrics themselves.
final _fullHeightByWidth = <double, double>{};

/// Height (physical px) by which Android's adjustResize already shrank this
/// view for the IME. With adjustResize the engine has been seen to still
/// report the keyboard in viewPadding (and later viewInsets) — device log
/// (captured while targetSdk was 29): view 1499 of 2400, viewPadding.bottom 901, viewInsets.bottom 0 then
/// 901 — so that amount must not be subtracted a second time.
double _imeResizedPhysical(FlutterView view) {
  final size = view.physicalSize;
  final full = _fullHeightByWidth[size.width];
  if (full == null || size.height > full) {
    _fullHeightByWidth[size.width] = size.height;
    return 0;
  }
  final keyboard = math.max(view.viewInsets.bottom, view.viewPadding.bottom);
  return math.max(0, math.min(keyboard, full - size.height));
}

/// 浮层/模态窗口的避让边距：避开导航栏（横屏时还有侧边栏、刘海），顶部仍画到状态栏下面。
///
/// 读取窗口自身的 padding 而不是继承的 MediaQuery：OverlayPortal 的子树继承宿主的
/// MediaQuery，而页面根的 SafeArea 已经把底部 padding 去掉了。
EdgeInsets systemBarOverlayInsets(BuildContext context) {
  MediaQuery.sizeOf(context);
  MediaQuery.viewInsetsOf(context);
  final view = View.of(context);
  final dpr = view.devicePixelRatio;
  final p = view.viewPadding;
  final bottom = math.max(0.0, p.bottom - _imeResizedPhysical(view));
  return EdgeInsets.only(left: p.left / dpr, right: p.right / dpr, bottom: bottom / dpr);
}

/// 仍压在本视图上的键盘高度（逻辑像素）；adjustResize 已缩小视图时只剩未被抵消的部分。
double keyboardOverlap(BuildContext context) {
  MediaQuery.viewInsetsOf(context);
  final view = View.of(context);
  return math.max(0.0, view.viewInsets.bottom - _imeResizedPhysical(view)) / view.devicePixelRatio;
}
