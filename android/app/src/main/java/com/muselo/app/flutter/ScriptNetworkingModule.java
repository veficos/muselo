package com.muselo.app.flutter;

import com.facebook.react.bridge.*;
import com.facebook.react.modules.network.NetworkingModule;
import com.facebook.react.modules.blob.BlobModule;
import com.facebook.react.modules.blob.FileReaderModule;

/** Original RN Networking + Blob + FileReader over the ordered native queue. */
public final class ScriptNetworkingModule extends ReactContextBaseJavaModule {
  private NetworkingModule delegate;
  private BlobModule blobs;
  private FileReaderModule reader;
  public ScriptNetworkingModule(ReactApplicationContext context) { super(context); }
  @Override public String getName() { return "Networking"; }
  private NetworkingModule networking() {
    if (delegate == null) {
      ReactApplicationContext context = getReactApplicationContext();
      delegate = new NetworkingModule(context);
      context.registerNativeModule(NetworkingModule.class, delegate);
      delegate.initialize();
      blobs = new BlobModule(context);
      blobs.initialize();
      blobs.addNetworkingHandler();
      reader = new FileReaderModule(context);
    }
    return delegate;
  }
  @Override public void invalidate() {
    if (delegate == null) return;
    delegate.invalidate();
    blobs.invalidate();
    reader.invalidate();
    ReactApplicationContext context = getReactApplicationContext();
    context.unregisterNativeModule(NetworkingModule.class, delegate);
    context.unregisterNativeModule(BlobModule.class, blobs);
  }
  @ReactMethod public void sendRequest(String method, String url, double id,
      ReadableArray headers, ReadableMap data, String responseType,
      boolean incremental, double timeout, boolean credentials) {
    networking().sendRequest(method, url, id, headers, data, responseType,
        incremental, timeout, credentials);
  }
  @ReactMethod public void abortRequest(double id) { networking().abortRequest(id); }
  @ReactMethod public void createFromParts(ReadableArray parts, String id) {
    networking(); blobs.createFromParts(parts, id);
  }
  @ReactMethod public void releaseBlob(String id) { networking(); blobs.release(id); }
  @ReactMethod public void collectBlob(String id) { networking(); blobs.remove(id); }
  /** Text/base64 copies of a blob are several times its size; huge bodies are audio, not API data. */
  private static final double MAX_READ_BYTES = 32 * 1024 * 1024;

  private static boolean tooLarge(ReadableMap blob, Promise promise) {
    if (blob.hasKey("size") && !blob.isNull("size") && blob.getDouble("size") > MAX_READ_BYTES) {
      promise.reject("E_BLOB_TOO_LARGE", "The blob is too large to read");
      return true;
    }
    return false;
  }

  @ReactMethod public void readAsText(ReadableMap blob, String encoding, Promise promise) {
    networking();
    if (tooLarge(blob, promise)) return;
    try {
      readText(blob, encoding, promise);
    } catch (OutOfMemoryError e) {
      promise.reject("E_OUT_OF_MEMORY", "Out of memory while reading the blob");
    }
  }

  private void readText(ReadableMap blob, String encoding, Promise promise) {
    reader.readAsText(blob, encoding, new Promise() {
      public void resolve(Object value) { promise.resolve("x" + (String) value); }
      public void reject(String c, String m) { promise.reject(c, m); }
      public void reject(String c, Throwable e) { promise.reject(c, e); }
      public void reject(Throwable e) { promise.reject(e); }
      public void reject(String m) { promise.reject(m); }
      public void reject(String c, String m, Throwable e) { promise.reject(c, m, e); }
    });
  }
  @ReactMethod public void readAsDataURL(ReadableMap blob, Promise promise) {
    networking();
    if (tooLarge(blob, promise)) return;
    try {
      reader.readAsDataURL(blob, promise);
    } catch (OutOfMemoryError e) {
      promise.reject("E_OUT_OF_MEMORY", "Out of memory while reading the blob");
    }
  }
}
