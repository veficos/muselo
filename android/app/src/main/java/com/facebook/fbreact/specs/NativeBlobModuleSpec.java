package com.facebook.fbreact.specs;

import com.facebook.react.bridge.*;

/** RN 0.73.11 BlobModule generated-spec ABI. */
public abstract class NativeBlobModuleSpec extends ReactContextBaseJavaModule {
  public static final String NAME = "BlobModule";
  public NativeBlobModuleSpec(ReactApplicationContext context) { super(context); }
  @Override public String getName() { return NAME; }
  public abstract void addNetworkingHandler();
  public abstract void createFromParts(ReadableArray parts, String blobId);
  public abstract void release(String blobId);
}
