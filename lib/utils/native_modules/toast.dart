import 'dart:async';
import 'package:flutter/services.dart';

/// RN ToastAndroid's Android constants and void methods.
/// Offsets are pixels; Android owns display duration, placement and queuing.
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
