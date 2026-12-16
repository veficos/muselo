import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:jni/jni.dart';

bool _nativeUptimeEnabled = Platform.isAndroid;
bool get nativeUptimeEnabled => _nativeUptimeEnabled;

@visibleForTesting
set nativeUptimeEnabled(bool enabled) => _nativeUptimeEnabled = enabled;

final _clockClass = JClass.forName('android/os/SystemClock');
final _uptime = _clockClass.staticMethodId('uptimeMillis', '()J');

/// A separate synchronous native read for each caller. Keep the Java long as
/// an integer, including values beyond the exact range of a double.
int nativeUptimeMillis() => _uptime.call(_clockClass, jlong.type, []);
