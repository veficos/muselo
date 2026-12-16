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

/// Insets that keep RN overlay/Modal windows out of the navigation bar (and
/// side bars/cutouts in landscape) while still drawing behind the status bar.
///
/// Read the window's own padding rather than the inherited MediaQuery: an
/// MuseloModal's OverlayPortal child inherits its owner's MediaQuery, and page
/// roots wrap content in SafeArea, which has already removed the bottom
/// padding there. An RN Modal Dialog window is measured against the window.
EdgeInsets systemBarOverlayInsets(BuildContext context) {
  MediaQuery.sizeOf(context);
  MediaQuery.viewInsetsOf(context);
  final view = View.of(context);
  final dpr = view.devicePixelRatio;
  final p = view.viewPadding;
  final bottom = math.max(0.0, p.bottom - _imeResizedPhysical(view));
  return EdgeInsets.only(left: p.left / dpr, right: p.right / dpr, bottom: bottom / dpr);
}

/// Logical height of the keyboard that still overlaps this view. RN Dialog and
/// Popup pad by keyboardHeight inside a window the keyboard covers; when
/// adjustResize already shrank the Flutter view, the overlap is only the rest.
double keyboardOverlap(BuildContext context) {
  MediaQuery.viewInsetsOf(context);
  final view = View.of(context);
  return math.max(0.0, view.viewInsets.bottom - _imeResizedPhysical(view)) / view.devicePixelRatio;
}
