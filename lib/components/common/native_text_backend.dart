import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// The Android plugin supplies the original TextView layout and glyph metrics.
/// Actual platform availability matters here: Flutter host tests can emulate
/// Android's widget theme without having an Android engine/plugin.
bool get nativeTextEnabled {
  if (kIsWeb) return false;
  const override = String.fromEnvironment(
    'NATIVE_TEXT_EXPERIMENT',
    defaultValue: 'auto',
  );
  if (override == 'true') return true;
  if (override == 'false') return false;
  return Platform.isAndroid;
}
