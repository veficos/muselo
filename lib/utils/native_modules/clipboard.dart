import 'dart:async';
import 'package:flutter/services.dart';

abstract final class NativeClipboard {
  static const _channel = MethodChannel('com.muselo.app/clipboard');
  static void setString(String text) {
    unawaited(_channel.invokeMethod<void>('setString', [text]));
  }
}
