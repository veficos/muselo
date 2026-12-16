package com.muselo.app.flutter;

import com.facebook.react.bridge.Promise;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactContextBaseJavaModule;
import com.facebook.react.bridge.ReactMethod;

/**
 * Preserves MusicModule's argument-failure boundary for the Flutter player.
 * Numeric seeks already use the proven float/long conversion in Dart. Only
 * nonnumeric arguments reach this module, so RN-compatible extraction throws
 * before the method body and dispatches through the engine's shared queue.
 */
public final class PlayerArgumentsModule extends ReactContextBaseJavaModule {
  public PlayerArgumentsModule(ReactApplicationContext context) { super(context); }

  @Override public String getName() { return "TrackPlayerModule"; }

  @ReactMethod public void seekTo(final float seconds, final Promise callback) {
    callback.resolve(null);
  }

  @ReactMethod public void setRate(final float rate, final Promise callback) {
    callback.resolve(null);
  }

  @ReactMethod public void setVolume(final float volume, final Promise callback) {
    callback.resolve(null);
  }
}
