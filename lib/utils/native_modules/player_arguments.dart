import 'package:flutter/services.dart';

import '../legacy_undefined.dart';

const _channel = MethodChannel('com.muselo.app/playerArguments');

dynamic _bridgeValue(dynamic value) {
  if (value is LegacyUndefined) return null;
  if (value is List) return value.map(_bridgeValue).toList();
  if (value is Map) {
    return {
      for (final entry in value.entries)
        if (entry.value is! LegacyUndefined)
          entry.key: _bridgeValue(entry.value),
    };
  }
  return value;
}

/// Called only for nonnumeric arguments after the original setup guard.
/// Android extraction throws before invoking the module body; its channel
/// Future stays pending while the existing native error handler runs.
Future<void> dispatchInvalidSeek(dynamic seconds) =>
    _channel.invokeMethod<void>('seekTo', [_bridgeValue(seconds)]);

Future<void> dispatchInvalidVolume(dynamic volume) =>
    _channel.invokeMethod<void>('setVolume', [_bridgeValue(volume)]);

Future<void> dispatchInvalidRate(dynamic rate) =>
    _channel.invokeMethod<void>('setRate', [_bridgeValue(rate)]);
