package com.muselo.app.flutter;

import android.content.Intent;
import android.net.Uri;
import android.nfc.NfcAdapter;
import com.facebook.react.bridge.Arguments;
import com.facebook.react.bridge.WritableMap;
import io.flutter.plugin.common.PluginRegistry;
import android.os.Handler;
import android.os.Looper;
import androidx.annotation.NonNull;
import androidx.lifecycle.Lifecycle;
import androidx.lifecycle.LifecycleEventObserver;
import androidx.lifecycle.LifecycleOwner;
import com.facebook.react.common.LifecycleState;
import com.facebook.react.bridge.ReactApplicationContext;
import com.masteratul.exceptionhandler.ReactNativeExceptionHandlerModule;
import com.ryanheise.audioservice.AudioServiceHeadlessTasks;
import java.util.ArrayList;
import java.util.List;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.embedding.engine.plugins.lifecycle.HiddenLifecycleReference;
import io.flutter.plugin.common.MethodChannel;

/** Owns the original native modules for the lifetime of one Flutter engine. */
public final class NativeModulesPlugin implements FlutterPlugin, ActivityAware, LifecycleEventObserver {
  private final Handler main = new Handler(Looper.getMainLooper());
  private final List<FlutterBridge> bridges = new ArrayList<>();
  private ReactApplicationContext context;
  private NativeModuleQueue queue;
  private MethodChannel errors;
  private NativeScrollChannel scrollEvents;
  private NativeTimingChannel timing;
  private NativeLayoutEventsChannel layoutEvents;
  private NativeRuntimeMessageQueue runtimeMessages;
  private PlayLineAnimationChannel playLineAnimation;
  private PlayLineViewFactory playLineViews;
  private AudioServiceHeadlessTasks.Listener playbackTaskListener;
  private Lifecycle lifecycle;
  private ActivityPluginBinding activityBinding;
  private PluginRegistry.NewIntentListener intentListener;
  private PluginRegistry.ActivityResultListener resultListener;

  public static void install(FlutterEngine engine) {
    if (!engine.getPlugins().has(NativeModulesPlugin.class)) {
      try {
        engine.getPlugins().add(new NativeModulesPlugin());
      } catch (RuntimeException | Error failure) {
        try {
          engine.getPlugins().remove(NativeModulesPlugin.class);
        } catch (RuntimeException | Error cleanup) {
          failure.addSuppressed(cleanup);
        }
        throw failure;
      }
    }
  }

  @Override public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
    context = new ReactApplicationContext(binding.getApplicationContext());
    queue = new NativeModuleQueue();
    try {
      attachModules(binding);
      runtimeMessages = new NativeRuntimeMessageQueue();
      scrollEvents = new NativeScrollChannel(binding.getBinaryMessenger(), context, runtimeMessages);
      timing = new NativeTimingChannel(binding.getBinaryMessenger(), context, queue, runtimeMessages);
      layoutEvents = new NativeLayoutEventsChannel(binding.getBinaryMessenger(), context, runtimeMessages);
      playLineAnimation = new PlayLineAnimationChannel(binding.getBinaryMessenger(), context, runtimeMessages);
      playLineViews = new PlayLineViewFactory(binding, playLineAnimation, runtimeMessages);
      final NativeTimingChannel engineTiming = timing;
      final ReactApplicationContext engineContext = context;
      playbackTaskListener = new AudioServiceHeadlessTasks.Listener() {
        @Override public int onStart(Object serviceIdentity) {
          return engineTiming.startHeadlessTask(serviceIdentity);
        }
        @Override public boolean onFinish(int taskId) {
          return engineTiming.finishHeadlessTask(taskId);
        }
        @Override public boolean hasDesktopLyricSession() {
          return engineContext.hasDesktopLyricSession();
        }

      };
      AudioServiceHeadlessTasks.register(binding.getBinaryMessenger(), playbackTaskListener);
    } catch (RuntimeException | Error failure) {
      try {
        onDetachedFromEngine(binding);
      } catch (RuntimeException | Error cleanup) {
        failure.addSuppressed(cleanup);
      }
      throw failure;
    }
  }

  private void attachModules(FlutterPluginBinding binding) {
    String[][] modules = {
      {"com.muselo.app.cache.CacheModule", "cache"},
      {"com.muselo.app.lyric.LyricModule", "lyricDesktop"},
      {"com.muselo.app.utils.UtilsModule", "utils"},
      {"com.muselo.app.crypto.CryptoModule", "crypto"},
      {"com.ocetnik.timer.BackgroundTimerModule", "backgroundTimer"},
      {"com.muselo.app.flutter.ScriptNetworkingModule", "scriptNetworking"},
      {"com.localmediametadata.LocalMediaMetadataModule", "localMediaMetadata"},
      {"com.muselo.app.flutter.SyncWebSocketModule", "syncWebSocket"},
      {"com.muselo.app.flutter.AndroidToastModule", "toast"},
      {"com.muselo.app.flutter.AndroidIntentModule", "intent"},
      {"com.reactnativecommunity.clipboard.ClipboardModule", "clipboard"},
      {"com.muselo.app.flutter.PlayerArgumentsModule", "playerArguments"},
      {"com.filesystem.FileSystemModule", "scopedFileSystem"},
    };
    for (String[] module : modules) {
      FlutterBridge bridge = FlutterBridge.register(binding.getBinaryMessenger(), context,
          queue, module[0], module[1]);
      bridges.add(bridge);
    }
    final List<FlutterBridge> engineBridges = new ArrayList<>(bridges);
    context.setEventSink(event -> {
      for (FlutterBridge bridge : engineBridges) bridge.emit(event);
    });
    ReactNativeExceptionHandlerModule exceptionModule = new ReactNativeExceptionHandlerModule(context);
    errors = new MethodChannel(binding.getBinaryMessenger(), "com.muselo.app/exceptionHandler");
    final MethodChannel errorChannel = errors;
    errors.setMethodCallHandler((call, result) -> {
      if (!"install".equals(call.method)) {
        result.notImplemented();
        return;
      }
      queue.execute(() -> {
        exceptionModule.setHandlerforNativeException(false, false, arguments ->
            main.post(() -> errorChannel.invokeMethod("nativeException", arguments[0])));
        main.post(() -> result.success(null));
      });
    });
  }

  @Override public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    if (errors != null) errors.setMethodCallHandler(null);
    if (context == null) return;
    if (playbackTaskListener != null) {
      AudioServiceHeadlessTasks.unregister(binding.getBinaryMessenger(), playbackTaskListener);
      playbackTaskListener = null;
    }
    final NativeTimingChannel detachedTiming = timing;
    timing = null;
    if (detachedTiming != null) detachedTiming.close();
    if (playLineViews != null) { playLineViews.close(); playLineViews = null; }
    if (playLineAnimation != null) {
      playLineAnimation.close();
      playLineAnimation = null;
    }
    for (FlutterBridge bridge : bridges) bridge.detach();
    context.setEventSink(null);
    detachActivity();
    if (scrollEvents != null) {
      scrollEvents.close();
      scrollEvents = null;
    }
    if (layoutEvents != null) {
      layoutEvents.close();
      layoutEvents = null;
    }
    if (runtimeMessages != null) {
      runtimeMessages.close();
      runtimeMessages = null;
    }
    final List<FlutterBridge> detached = new ArrayList<>(bridges);
    bridges.clear();
    final NativeModuleQueue detachedQueue = queue;
    queue = null;
    if (detachedQueue != null) {
      detachedQueue.execute(() -> {
        try {
          if (detachedTiming != null) detachedTiming.invalidate();
          for (FlutterBridge bridge : detached) bridge.invalidate();
        } finally {
          detachedQueue.close();
        }
      });
    }
    errors = null;
  }

  @Override public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
    detachActivity();
    context.setCurrentActivity(binding.getActivity());
    activityBinding = binding;
    intentListener = intent -> {
      if (activityBinding != binding || !context.hasActiveReactInstance()) return false;
      String action = intent.getAction();
      Uri uri = intent.getData();
      if (uri != null && (Intent.ACTION_VIEW.equals(action)
          || NfcAdapter.ACTION_NDEF_DISCOVERED.equals(action))) {
        WritableMap map = Arguments.createMap();
        map.putString("url", uri.toString());
        context.emitDeviceEvent("url", map);
      }
      context.onNewIntent(binding.getActivity(), intent);
      return false;
    };
    binding.addOnNewIntentListener(intentListener);
    resultListener = (requestCode, resultCode, data) -> {
      if (activityBinding == binding && context.hasActiveReactInstance()) {
        context.onActivityResult(binding.getActivity(), requestCode, resultCode, data);
      }
      return false;
    };
    binding.addActivityResultListener(resultListener);
    lifecycle = binding.getActivity() instanceof LifecycleOwner
        ? ((LifecycleOwner) binding.getActivity()).getLifecycle()
        : ((HiddenLifecycleReference) binding.getLifecycle()).getLifecycle();
    lifecycle.addObserver(this);
  }
  @Override public void onDetachedFromActivityForConfigChanges() { detachActivity(); }
  @Override public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
    onAttachedToActivity(binding);
  }
  @Override public void onDetachedFromActivity() { detachActivity(); }

  @Override public void onStateChanged(@NonNull LifecycleOwner owner, @NonNull Lifecycle.Event event) {
    if (owner.getLifecycle() != lifecycle) return;
    LifecycleState state = context.getLifecycleState();
    if (event == Lifecycle.Event.ON_RESUME) {
      if (state != LifecycleState.RESUMED) context.onHostResume(context.getCurrentActivity());
    } else if (event == Lifecycle.Event.ON_PAUSE) {
      if (state == LifecycleState.BEFORE_CREATE) context.onHostResume(context.getCurrentActivity());
      if (state != LifecycleState.BEFORE_RESUME) context.onHostPause();
    } else if (event == Lifecycle.Event.ON_DESTROY) destroyHost();
  }

  private void destroyHost() {
    if (context.getLifecycleState() == LifecycleState.RESUMED) context.onHostPause();
    if (context.getLifecycleState() == LifecycleState.BEFORE_RESUME) context.onHostDestroy();
  }

  private void detachActivity() {
    if (activityBinding != null) {
      activityBinding.removeOnNewIntentListener(intentListener);
      activityBinding.removeActivityResultListener(resultListener);
      activityBinding = null;
      intentListener = null;
      resultListener = null;
    }
    if (lifecycle != null) {
      lifecycle.removeObserver(this);
      lifecycle = null;
      destroyHost();
    }
    context.setCurrentActivity(null);
  }
}
