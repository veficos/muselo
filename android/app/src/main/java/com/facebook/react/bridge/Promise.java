package com.facebook.react.bridge;

/** Flutter 移植：RN Promise 兼容层，结果回传给 MethodChannel.Result */
public interface Promise {
  void resolve(Object value);
  void reject(String code, String message);
  void reject(String code, Throwable e);
  void reject(Throwable e);
  void reject(String message);
  void reject(String code, String message, Throwable e);
}
