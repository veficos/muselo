package com.facebook.react.bridge;

import android.content.Context;
import android.content.ContextWrapper;

/** Common context surface used by the unchanged original native timer module. */
public abstract class ReactContext extends ContextWrapper {
  protected ReactContext(Context base) { super(base); }
  public JSExceptionHandler getExceptionHandler() {
    return error -> { throw error instanceof RuntimeException ? (RuntimeException) error : new RuntimeException(error); };
  }
  public abstract boolean hasActiveReactInstance();
  public abstract <T> T getJSModule(Class<T> type);
}
