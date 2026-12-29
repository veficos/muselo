import 'dart:math' as math;

import 'dart:ui' show FlutterView;

import 'package:flutter/widgets.dart';

// 每种视图宽度下见过的最大物理高度（即键盘未弹出时的完整高度）。
// 目标设备上 `FlutterView.display.size` 返回 (-1, -1)，只能从窗口指标本身学习未被缩小时的高度。
final _fullHeightByWidth = <double, double>{};

// Android adjustResize 为输入法已经把视图缩小了多少（物理像素）。
// 在 adjustResize 下，引擎仍可能在 viewPadding（随后在 viewInsets）里报告键盘高度——设备日志（targetSdk 29 时采集）：
// 视图高 1499 / 2400，viewPadding.bottom 901，viewInsets.bottom 先 0 后 901——所以这部分不能再减一次。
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

/// 浮层 / 模态窗口的避让边距（逻辑像素）：避开导航栏（横屏时还有侧边与刘海），顶部不避让，仍画到状态栏下面。
///
/// 读取窗口自身的 padding 而不是继承的 MediaQuery：OverlayPortal 的子树继承宿主的 MediaQuery，
/// 而页面根的 SafeArea 已经把底部 padding 去掉了。
EdgeInsets systemBarOverlayInsets(BuildContext context) {
  // 这两行只为建立依赖，让窗口尺寸或键盘变化时重建。
  MediaQuery.sizeOf(context);
  MediaQuery.viewInsetsOf(context);
  final view = View.of(context);
  final dpr = view.devicePixelRatio;
  final p = view.viewPadding;
  final bottom = math.max(0.0, p.bottom - _imeResizedPhysical(view));
  return EdgeInsets.only(left: p.left / dpr, right: p.right / dpr, bottom: bottom / dpr);
}

/// 仍压在本视图上的键盘高度（逻辑像素）；adjustResize 已缩小视图时只算未被抵消的部分。
double keyboardOverlap(BuildContext context) {
  MediaQuery.viewInsetsOf(context);
  final view = View.of(context);
  return math.max(0.0, view.viewInsets.bottom - _imeResizedPhysical(view)) / view.devicePixelRatio;
}
