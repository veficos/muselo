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
  // 系统「文字大小」不在这里折算：它由 Text 的 MediaQuery.textScaler（安卓原生文字为 scaledDensity）实时叠加，
  // 以前在此读一次 textScaleFactor 再除掉，系统设置被整体抵消，改了也不生效。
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

/// 手机端文字的最小字号（pt）。HIG 正文最小 11pt（typography.md › Specifications），
/// 这是叠加系统文字缩放之前的下限：系统缩放只会由用户主动放大 / 缩小。
const double kMinMobileTextSize = 11;

/// 设计稿字号 → 逻辑像素（未叠加用户字号与主题缩放）。
///
/// 手机：大屏按 min(宽, 高) / 设计稿 放大，最多 1.3 倍；窄屏（360dp 等）不缩小，
/// 否则 11pt 的说明文字会被缩到 10pt 以下。四舍五入而不是向下取整，避免整体偏小一号。
/// 桌面：宽高在 [initPixelRatio] 里固定为设计稿尺寸，系数恒为 1，保持原来的向下取整。
double getTextSize(num size) {
  final scaleWidth = _screenW / _designWidth;
  final scaleHeight = _screenH / _designHeight;
  final scale = min(min(scaleWidth, scaleHeight), 1.3);
  if (isDesktopPlatform) return (size * scale).floorToDouble();
  return (size * max(scale, 1.0)).roundToDouble();
}

/// 文字尺寸：设计稿 pt → 逻辑像素，叠加用户字号设置与当前主题的文字缩放。
/// 桌面版先把手机字号折算成桌面字号（见 [desktopTextSize]）。
///
/// 手机端设计字号 ≥ 11 的文字，叠加 80%/90% 字号设置或主题缩放后也不低于 [kMinMobileTextSize]；
/// 小于 11 的入参是按字号换算的间距 / 偏移（如歌词行的 setSpText(3)），原样换算不设下限。
/// 系统文字缩放不在这里，由 Text 的 MediaQuery.textScaler 叠加。
double setSpText(num size) {
  if (isDesktopPlatform) return getTextSize(desktopTextSize(size.toDouble())) * muselo.fontSize * museloTypography.scale;
  final v = getTextSize(size) * muselo.fontSize * museloTypography.scale;
  return size >= kMinMobileTextSize && v < kMinMobileTextSize ? kMinMobileTextSize : v;
}

/// 桌面专用组件的文字尺寸：传入的已经是桌面 pt（macOS 正文 13、最小 10），不再走手机→桌面曲线，
/// 也不向下取整；只叠加用户字号设置与主题文字缩放。只在 lib/desktop/** 与 isDesktopPlatform 分支里用。
double setDesktopSpText(num size) => size.toDouble() * muselo.fontSize * museloTypography.scale;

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

/// 系统「文字大小」设置的当前倍数（实时读取，改设置后立即变化）。
double get systemTextScale => WidgetsBinding.instance.platformDispatcher.textScaleFactor;

/// 内容文字允许的系统缩放上限。iOS 辅助功能大字号可到 3 倍以上，而列表行、播放栏多为定高布局，
/// 超过 2 倍（安卓系统设置的最大值）会大量截断；2 倍以内按系统设置原样放大。
const double kMaxSystemTextScale = 2.0;

/// 框架文字允许的系统缩放上限：框架文字已按 [chromeFactor] 叠加了用户字号（不超过 [kChromeScaleCap]），
/// 再乘系统缩放后「用户字号 × 系统文字大小」的总倍数仍不超过 [kChromeScaleCap]。
/// 由 MuseloText 所在的 [ChromeTextScaling] 区域使用。
double get chromeTextScaleMax => kChromeScaleCap / min(muselo.fontSize, kChromeScaleCap);

/// 框架用的高度 / 宽度缩放（随字号放大但封顶 [kChromeScaleCap]）。
double scaleChromeH(num size) => scaleSizeH(size) * chromeFactor;
double scaleChromeW(num size) => scaleSizeW(size) * chromeFactor;

double scaleSizeAbsHR(num size) =>
    size * 2 - (size * _scale / _pixelRatio).floorToDouble();
