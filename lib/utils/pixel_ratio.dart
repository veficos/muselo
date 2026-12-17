import 'dart:math';
import 'dart:ui';
import 'package:flutter/widgets.dart' show WidgetsBinding;

import '../config/global_data.dart';
import '../theme/typography.dart';
import 'platform_features.dart' show isDesktopPlatform;
import 'window_size_tools.dart';

const _designWidth = 375.0;
const _designHeight = 667.0;

double _screenW = 375;
double _screenH = 667;
double _fontScale = 1;
double _pixelRatio = 2;
double _scale = 2;

/// 在 runApp 前调用
void initPixelRatio({Size? startupWindow}) {
  final dispatcher = WidgetsBinding.instance.platformDispatcher;
  final view = dispatcher.implicitView ?? dispatcher.views.first;
  final startupMetrics = windowSizeTools.startupPixelMetrics;
  _pixelRatio = startupMetrics?.density ?? view.devicePixelRatio;
  final initialWindow = startupWindow ?? windowSizeTools.getSize();
  final size = initialWindow == Size.zero
      ? view.physicalSize / _pixelRatio
      : initialWindow;
  _screenW = size.width;
  _screenH = size.height;
  if (_screenW > _screenH) {
    final t = _screenW;
    _screenW = _screenH;
    _screenH = t;
  }
  _fontScale = startupMetrics?.fontScale ?? dispatcher.textScaleFactor;
  final screenPxW = (_screenW * _pixelRatio).roundToDouble();
  final screenPxH = (_screenH * _pixelRatio).roundToDouble();
  _scale = min(min(screenPxW / _designWidth, screenPxH / _designHeight), 3.1);
  // 桌面版：窗口大小随时会变，也不是手机屏，设计尺寸 1:1 对应逻辑像素（鼠标指针的点按区比手指小）。
  if (isDesktopPlatform) {
    _screenW = _designWidth;
    _screenH = _designHeight;
    _scale = _pixelRatio;
  }
}

/// 设置text
double getTextSize(num size) {
  final scaleWidth = _screenW / _designWidth;
  final scaleHeight = _screenH / _designHeight;
  final scale = min(min(scaleWidth, scaleHeight), 1.3);
  return (size * scale / _fontScale).floorToDouble();
}

/// 文字尺寸：设计稿 pt → 逻辑像素，叠加用户字号设置与当前主题的文字缩放。
/// 桌面版先把手机字号折算成桌面字号（见 [desktopTextSize]）。
double setSpText(num size) =>
    getTextSize(isDesktopPlatform ? desktopTextSize(size.toDouble()) : size) * muselo.fontSize * museloTypography.scale;

/// 手机字号 → 桌面字号。macOS 正文是 13pt、iOS 是 17pt（typography.md › Specifications），
/// 鼠标操作的界面信息更密；中文笔画多，正文取 14 而不是 13。分段线性、单调，主题脚本给的字号比例保持不变。
const _desktopTextCurve = <(double, double)>[
  (0, 0),
  (10, 10),
  (13, 12),
  (17, 14),
  (22, 17),
  (34, 26),
  (80, 60),
];

double desktopTextSize(double size) {
  for (var i = 1; i < _desktopTextCurve.length; i++) {
    final (x1, y1) = _desktopTextCurve[i];
    if (size <= x1) {
      final (x0, y0) = _desktopTextCurve[i - 1];
      return y0 + (size - x0) * (y1 - y0) / (x1 - x0);
    }
  }
  return size * 0.75;
}

/// 设置高度
double scaleSizeH(num size) =>
    (size * _scale / _pixelRatio).floorToDouble() * muselo.fontSize;

/// 设置宽度
double scaleSizeW(num size) =>
    (size * _scale / _pixelRatio).floorToDouble() * muselo.fontSize;

/// 界面框架（底部迷你播放器 / 导航胶囊、顶部导航栏）随字号放大的上限。
/// 内容文字可放大到 2 倍，框架只到 1.3 倍：HIG 要求优先放大内容，
/// 而不是让标签栏、工具栏跟着变大挤占屏幕（typography.md › Conveying hierarchy）。
const double kChromeScaleCap = 1.3;

/// 框架尺寸相对内容尺寸的折算系数：字号 ≤ 1.3 时为 1，超出后按比例收回。
double get chromeFactor {
  final f = muselo.fontSize;
  return f <= kChromeScaleCap ? 1 : kChromeScaleCap / f;
}

/// 框架用的高度 / 宽度缩放（随字号放大但封顶 [kChromeScaleCap]）。
double scaleChromeH(num size) => scaleSizeH(size) * chromeFactor;
double scaleChromeW(num size) => scaleSizeW(size) * chromeFactor;

double scaleSizeAbsHR(num size) =>
    size * 2 - (size * _scale / _pixelRatio).floorToDouble();
