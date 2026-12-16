import 'dart:io';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:jni/jni.dart';
import 'common.dart' show dateFormat;

@visibleForTesting
bool nativeLocaleDateEnabled = Platform.isAndroid;

final _dateClass = JClass.forName('com/muselo/app/flutter/LocaleDate');
final _format = _dateClass.staticMethodId('format', '(J)Ljava/lang/String;');

/// The original unnamed-source label uses the system's locale and time zone.
/// This call stays synchronous so naming precedes the random draw, second
/// clock read, metadata insertion and persistence in addUserApi.
String localeDateString(DateTime date) {
  if (!nativeLocaleDateEnabled) return dateFormat(date);
  final result = _format.call(_dateClass, JString.type, [
    date.millisecondsSinceEpoch,
  ]);
  return result.toDartString(releaseOriginal: true);
}
