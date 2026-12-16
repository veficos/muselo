package com.facebook.react.modules.blob;

import com.facebook.react.bridge.ReactApplicationContext;

/** Flutter owns Blob views in Dart, so script_blob.dart installs a Dart finalizer
 * for each shared collector instead of installing the RN JSI HostObject factory.
 * Both explicit release and collector removal address this registered store.
 * GC timing/thread/isolate teardown equivalence is not claimed by this adapter. */
final class BlobCollector {
  static void install(ReactApplicationContext context, BlobModule module) {
    context.registerNativeModule(BlobModule.class, module);
  }
}
