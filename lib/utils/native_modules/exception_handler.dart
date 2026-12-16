import 'package:flutter/services.dart';

const _channel = MethodChannel('com.muselo.app/exceptionHandler');

/// Native fatal errors are delivered separately from individual method results.
Future<void> installNativeExceptionHandler(void Function(String) onError) {
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'nativeException') onError(call.arguments as String);
  });
  return _channel.invokeMethod<void>('install');
}
