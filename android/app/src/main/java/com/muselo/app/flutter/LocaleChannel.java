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

/** Batch collation keeps sorting off the platform thread and preserves equal-value order. */
public final class LocaleChannel {
  private static final java.util.Map<BinaryMessenger, java.lang.ref.WeakReference<LocaleChannel>> owners = new java.util.WeakHashMap<>();
  private final BinaryMessenger messenger;
  private final MethodChannel channel;
  private volatile boolean closed;

  private final ExecutorService worker = Executors.newSingleThreadExecutor();
  private final Handler main = new Handler(Looper.getMainLooper());
  private static String fromCodeUnits(List<Number> units) {
    if (units == null) return null;
    char[] chars = new char[units.size()];
    for (int i = 0; i < chars.length; i++) chars[i] = (char) units.get(i).intValue();
    return new String(chars);
  }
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
      if (call.method.equals("lowercase")) {
        List<List<Number>> values = call.argument("values");
        worker.execute(() -> {
          try {
            List<List<Integer>> lowered = new ArrayList<>();
            for (List<Number> value : values) {
              String text = fromCodeUnits(value).toLowerCase(Locale.ENGLISH);
              List<Integer> units = new ArrayList<>(text.length());
              for (int i = 0; i < text.length(); i++) units.add((int) text.charAt(i));
              lowered.add(units);
            }
            complete(() -> result.success(lowered));
          } catch (Exception e) { complete(() -> result.error("lowercase", e.toString(), null)); }
        });
        return;
      }
      if (call.method.equals("casingData")) {
        List<Number> points = call.argument("points");
        List<Number> lowercasePoints = call.argument("lowercasePoints");
        worker.execute(() -> {
          try {
            List<Integer> undefined = new ArrayList<>();
            for (Number point : points) {
              int code = point.intValue();
              boolean defined = android.icu.lang.UCharacter.isDefined(code);
              if (!defined) undefined.add(code);
            }
            java.util.Map<Integer, String> lowercase = new java.util.HashMap<>();
            for (Number point : lowercasePoints) {
              int code = point.intValue();
              String value = new String(Character.toChars(code));
              lowercase.put(code,
                  android.icu.lang.UCharacter.toLowerCase(android.icu.util.ULocale.ROOT, value));
            }
            java.util.Map<String, Object> data = new java.util.HashMap<>();
            data.put("undefined", undefined); data.put("lowercase", lowercase);
            complete(() -> result.success(data));
          } catch (Exception e) { complete(() -> result.error("unicode", e.toString(), null)); }
        });
        return;
      }
      if (!call.method.equals("sort")) { result.notImplemented(); return; }
      List<String> values = call.argument("values");
      List<List<Number>> codeUnits = call.argument("codeUnits");
      String language = call.argument("locale");
      boolean descending = Boolean.TRUE.equals(call.argument("descending"));
      worker.execute(() -> {
        try {
          List<String> strings = values;
          if (codeUnits != null) {
            strings = new ArrayList<>();
            for (List<Number> units : codeUnits) strings.add(fromCodeUnits(units));
          }
          final List<String> sortValues = strings;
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
