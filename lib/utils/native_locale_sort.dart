import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:jni/jni.dart';
import 'native_modules/locale.dart';

@visibleForTesting
bool nativeLocaleSortEnabled = Platform.isAndroid;
final _sortClass = JClass.forName('com/muselo/app/flutter/LocaleSort');
final _order = _sortClass.staticMethodId(
  'order',
  '([Ljava/lang/String;Ljava/lang/String;Z)[I',
);

/// Android's synchronous JNI path keeps sorting and update dispatch in the
/// same task. UTF-16 JNI strings retain null, NUL and lone surrogate values.
FutureOr<List<int>> immediateSortOrder(
  List<String?> values, {
  required String locale,
  required bool descending,
}) {
  if (!nativeLocaleSortEnabled)
    return sortOrder(
      values,
      locale: locale,
      descending: descending,
      preserveCodeUnits: true,
    );
  return using((arena) {
    final strings = JArray.of(JString.nullableType, [
      for (final value in values)
        if (value == null) null else value.toJString()..releasedBy(arena),
    ])..releasedBy(arena);
    final language = locale.toJString()..releasedBy(arena);
    final result = _order.call(_sortClass, JIntArray.type, [
      strings,
      language,
      descending,
    ])..releasedBy(arena);
    return result.toList();
  });
}
