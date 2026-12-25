package com.muselo.app.flutter;

import java.text.Collator;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import android.os.Handler;
import android.os.Looper;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.MethodCall;

/**
 * 通道 com.muselo.app/locale，只提供 sort：按 locale 的 Collator 对字符串批量排序，返回排序后的
 * 原始下标列表。排序在 worker 线程执行，不占平台线程；List.sort 稳定，相等值保持原顺序，
 * null 排在最前。
 */
public final class LocaleChannel {
  private static final java.util.Map<BinaryMessenger, java.lang.ref.WeakReference<LocaleChannel>> owners = new java.util.WeakHashMap<>();
  private final BinaryMessenger messenger;
  private final MethodChannel channel;
  private volatile boolean closed;

  private final ExecutorService worker = Executors.newSingleThreadExecutor();
  private final Handler main = new Handler(Looper.getMainLooper());
  public LocaleChannel(BinaryMessenger messenger) {
    this.messenger = messenger;
    channel = new MethodChannel(messenger, "com.muselo.app/locale");
    synchronized (owners) {
      owners.put(messenger, new java.lang.ref.WeakReference<>(this));
      channel.setMethodCallHandler(this::call);
    }
  }

  private synchronized void call(MethodCall call, MethodChannel.Result result) {
    if (closed) { result.error("channel_closed", "Locale channel is closed", null); return; }
      if (!call.method.equals("sort")) { result.notImplemented(); return; }
      List<String> values = call.argument("values");
      String language = call.argument("locale");
      boolean descending = Boolean.TRUE.equals(call.argument("descending"));
      worker.execute(() -> {
        try {
          final List<String> sortValues = values;
          Locale locale = language == null || language.isEmpty() ? Locale.getDefault() : Locale.forLanguageTag(language.replace('_', '-'));
          Collator collator = Collator.getInstance(locale);
          collator.setDecomposition(Collator.CANONICAL_DECOMPOSITION);
          List<Integer> order = new ArrayList<>();
          for (int i = 0; i < sortValues.size(); i++) order.add(i);
          order.sort((a, b) -> {
            String left = sortValues.get(a), right = sortValues.get(b);
            int compared = left == null ? (right == null ? 0 : -1) : right == null ? 1 : collator.compare(left, right);
            return descending ? -compared : compared;
          });
          complete(() -> result.success(order));
        } catch (Exception e) { complete(() -> result.error("collation", e.toString(), null)); }
      });
  }
  private void complete(Runnable response) {
    main.post(() -> { if (!closed) response.run(); });
  }

  public synchronized void close() {
    if (closed) return;
    closed = true;
    synchronized (owners) {
      java.lang.ref.WeakReference<LocaleChannel> current = owners.get(messenger);
      if (current != null && current.get() == this) {
        channel.setMethodCallHandler(null);
        owners.remove(messenger);
      }
    }
    worker.shutdown();
  }
}
