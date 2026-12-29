package com.ryanheise.audioservice;

import android.os.Looper;
import android.util.Log;
import java.lang.ref.WeakReference;
import java.util.IdentityHashMap;
import java.util.HashMap;
import java.util.Map;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;

/** The short TrackPlayer service-registration task, owned by its actual engine. */
public final class AudioServiceHeadlessTasks {
    public interface Listener {
        int onStart(Object serviceIdentity);
        boolean onFinish(int taskId);
        default boolean hasDesktopLyricSession() { return false; }

    }

    private static final Map<BinaryMessenger, Entry> entries = new IdentityHashMap<>();

    private AudioServiceHeadlessTasks() {}

    private static void assertUiThread() {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            throw new IllegalStateException("Playback service tasks require the UI thread");
        }
    }

    public static void register(BinaryMessenger messenger, Listener listener) {
        assertUiThread();
        if (entries.containsKey(messenger)) {
            throw new IllegalStateException("Playback service task listener already registered");
        }
        entries.put(messenger, new Entry(messenger, listener));
    }

    public static void unregister(BinaryMessenger messenger, Listener listener) {
        assertUiThread();
        Entry entry = entries.get(messenger);
        if (entry == null || entry.listener != listener) return;
        entries.remove(messenger);
        entry.closed = true;
        entry.channel.setMethodCallHandler(null);
        // Engine teardown owns registry disposal. Service destruction itself
        // does not finish a task in the original HeadlessJsTaskService.
    }


    /** Service retirement must not terminate a live desktop application session. */
    static boolean hasDesktopLyricSession(BinaryMessenger messenger) {
        assertUiThread();
        Entry entry = entries.get(messenger);
        return entry != null && !entry.closed && entry.listener.hasDesktopLyricSession();
    }

    static void serviceConfigured(BinaryMessenger messenger, Object serviceIdentity) {
        assertUiThread();
        Entry entry = entries.get(messenger);
        if (entry == null) {
            throw new IllegalStateException("Playback service engine has no task listener");
        }
        if (entry.startup == null || entry.startup.service.get() != serviceIdentity) {
            entry.startup = new Startup(serviceIdentity);
        }
        entry.startIfReady();
    }

    /** This app's service can create its engine without ever creating an Activity. */
    static void installEngine(FlutterEngine engine) {
        try {
            Class.forName("com.muselo.app.flutter.StartupPlugins")
                    .getMethod("install", FlutterEngine.class).invoke(null, engine);
        } catch (ReflectiveOperationException failure) {
            throw new IllegalStateException("Cannot install playback service startup channels", failure);
        }
    }

    private static final class Startup {
        final WeakReference<Object> service;
        boolean started;

        Startup(Object service) { this.service = new WeakReference<>(service); }
    }

    private static final class Entry {
        final Listener listener;
        final MethodChannel channel;
        Startup startup;
        boolean closed;

        Entry(BinaryMessenger messenger, Listener listener) {
            this.listener = listener;
            channel = new MethodChannel(messenger, "com.muselo.app/playbackService");
            channel.setMethodCallHandler((call, result) -> {
                if (!"register".equals(call.method)) {
                    result.notImplemented();
                    return;
                }
                result.success(null);
            });
        }

        void startIfReady() {
            Startup current = startup;
            if (closed || current == null || current.started) return;
            Object currentService = current.service.get();
            if (currentService == null) return;
            // AudioService may warm up while merely binding its MediaBrowser.
            // Only the configured service/handler connection starts this task.
            // Playback, visibility and foreground-notification changes do not.
            current.started = true;
            final int taskId = listener.onStart(currentService);
            Map<String, Object> request = new HashMap<>();
            request.put("taskId", taskId);
            request.put("completion", "timing");
            channel.invokeMethod("start", request, new MethodChannel.Result() {
                @Override public void success(Object value) {
                    // Successful Dart providers send finish through the serial
                    // timing ingress. A response arrives on the platform lane
                    // and must not race/overtake that source-ordered command.
                }

                @Override public void error(String code, String message, Object details) {
                    // AppRegistry keeps an ordinary rejected task active. Only
                    // successful completion (or its explicit retry policy)
                    // notifies HeadlessJsTaskSupport that the task finished.
                    // Registration failure does not reject native player setup.
                    Log.e("PlaybackServiceTask", code + ": " + message);
                }

                @Override public void notImplemented() {
                    // AppRegistry also finishes when no provider is registered.
                    if (closed) return;
                    listener.onFinish(taskId);
                }
            });
        }
    }
}
