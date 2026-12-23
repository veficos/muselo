package com.muselo.app.flutter;

import androidx.annotation.NonNull;

import com.muselo.app.lyric.LyricModule;
import com.muselo.app.utils.UtilsModule;
import com.ryanheise.audioservice.AudioServiceHeadlessTasks;

import java.util.ArrayList;
import java.util.List;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.PluginRegistry;

/** Owns the native channel modules for the lifetime of one Flutter engine. */
public final class NativeModulesPlugin implements FlutterPlugin, ActivityAware {
  private final List<ChannelModule> modules = new ArrayList<>();
  private ModuleHost host;
  private IntentModule intents;
  private AudioServiceHeadlessTasks.Listener playbackTaskListener;
  private ActivityPluginBinding activityBinding;
  private PluginRegistry.NewIntentListener intentListener;
  private PluginRegistry.ActivityResultListener resultListener;

  public static void install(FlutterEngine engine) {
    if (!engine.getPlugins().has(NativeModulesPlugin.class)) {
      engine.getPlugins().add(new NativeModulesPlugin());
    }
  }

  @Override public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
    host = new ModuleHost(binding.getApplicationContext());
    BinaryMessenger messenger = binding.getBinaryMessenger();
    intents = new IntentModule(messenger, host);
    modules.add(intents);
    modules.add(new UtilsModule(messenger, host));
    modules.add(new LyricModule(messenger, host));
    modules.add(new ToastModule(messenger, host));
    modules.add(new ScopedFileSystemModule(messenger, host));

    final ModuleHost engineHost = host;
    // Task ids are only handed to Dart; Dart timers need no background bookkeeping.
    playbackTaskListener = new AudioServiceHeadlessTasks.Listener() {
      private int lastTaskId;
      @Override public int onStart(Object serviceIdentity) { return ++lastTaskId; }
      @Override public boolean onFinish(int taskId) { return true; }
      @Override public boolean hasDesktopLyricSession() { return engineHost.hasDesktopLyricSession(); }
    };
    AudioServiceHeadlessTasks.register(messenger, playbackTaskListener);
  }

  @Override public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    if (host == null) return;
    if (playbackTaskListener != null) {
      AudioServiceHeadlessTasks.unregister(binding.getBinaryMessenger(), playbackTaskListener);
      playbackTaskListener = null;
    }
    detachActivity();
    for (ChannelModule module : modules) module.dispose();
    modules.clear();
    intents = null;
    host.close();
    host = null;
  }

  @Override public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
    detachActivity();
    host.setActivity(binding.getActivity());
    activityBinding = binding;
    intentListener = intent -> {
      if (activityBinding == binding && intents != null) intents.onNewIntent(intent);
      return false;
    };
    binding.addOnNewIntentListener(intentListener);
    resultListener = (requestCode, resultCode, data) ->
        activityBinding == binding && host.dispatchActivityResult(requestCode, resultCode, data);
    binding.addActivityResultListener(resultListener);
  }
  @Override public void onDetachedFromActivityForConfigChanges() { detachActivity(); }
  @Override public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
    onAttachedToActivity(binding);
  }
  @Override public void onDetachedFromActivity() { detachActivity(); }

  private void detachActivity() {
    if (activityBinding != null) {
      activityBinding.removeOnNewIntentListener(intentListener);
      activityBinding.removeActivityResultListener(resultListener);
      activityBinding = null;
      intentListener = null;
      resultListener = null;
    }
    if (host != null) host.setActivity(null);
  }
}
