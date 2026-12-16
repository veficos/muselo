package com.facebook.fbreact.specs;

import com.facebook.react.bridge.*;

/** RN 0.73.11 FileReaderModule generated-spec ABI. */
public abstract class NativeFileReaderModuleSpec extends ReactContextBaseJavaModule {
  public static final String NAME = "FileReaderModule";
  public NativeFileReaderModuleSpec(ReactApplicationContext context) { super(context); }
  @Override public String getName() { return NAME; }
  public abstract void readAsText(ReadableMap blob, String encoding, Promise promise);
  public abstract void readAsDataURL(ReadableMap blob, Promise promise);
}
