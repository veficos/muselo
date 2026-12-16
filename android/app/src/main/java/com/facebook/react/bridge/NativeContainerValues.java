package com.facebook.react.bridge;

import java.util.Collection;
import java.util.Map;

/** Value types exposed by RN's imported native map/array caches. */
final class NativeContainerValues {
  private NativeContainerValues() {}

  @SuppressWarnings("unchecked")
  static Object imported(Object value) {
    if (value instanceof Number) return ((Number) value).doubleValue();
    if (value instanceof ReadableMap || value instanceof ReadableArray) return value;
    if (value instanceof Map) return new ReadableMap((Map<String, Object>) value);
    if (value instanceof Collection) return new ReadableArray((Collection<?>) value);
    return value;
  }

  static Object copied(Object value) {
    if (value instanceof ReadableMap) return ((ReadableMap) value).toHashMap();
    if (value instanceof ReadableArray) return ((ReadableArray) value).toArrayList();
    return value;
  }

  static ReadableType type(Object value) {
    if (value == null) return ReadableType.Null;
    if (value instanceof Boolean) return ReadableType.Boolean;
    if (value instanceof Number) return ReadableType.Number;
    if (value instanceof String) return ReadableType.String;
    if (value instanceof ReadableMap) return ReadableType.Map;
    if (value instanceof ReadableArray) return ReadableType.Array;
    throw new IllegalArgumentException("Unsupported native container value: " + value.getClass().getName());
  }

  static String nativeName(Class<?> type) {
    if (ReadableMap.class.isAssignableFrom(type)) return "ReadableNativeMap";
    if (ReadableArray.class.isAssignableFrom(type)) return "ReadableNativeArray";
    return type.getSimpleName();
  }
}
