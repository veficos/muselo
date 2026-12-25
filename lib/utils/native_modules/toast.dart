import 'dart:async';
import 'package:flutter/services.dart';

/// 对应原版 RN ToastAndroid 的常量与方法（仅 Android）。
/// 偏移量单位为像素；显示时长、位置和排队都由 Android 系统负责。gravity 常量即 Android Gravity 的取值。
abstract final class NativeToast {
  static const short = 0;
  static const long = 1;
  static const top = 49;
  static const bottom = 81;
  static const center = 17;
  static const _channel = MethodChannel('com.muselo.app/toast');

  static void showWithGravityAndOffset(
      String message, num duration, num gravity, num xOffset, num yOffset) {
    unawaited(_channel.invokeMethod<void>(
        'showWithGravityAndOffset', [message, duration, gravity, xOffset, yOffset]));
  }
}
