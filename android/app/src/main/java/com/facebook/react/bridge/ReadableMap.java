package com.facebook.react.bridge;

import java.util.HashMap;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;

/** Typed reads over the values imported from the Flutter wire codec. */
public class ReadableMap extends LinkedHashMap<String, Object> {
  public ReadableMap() { super(); }
  public ReadableMap(Map<String, Object> values) {
    if (values != null) putAll(values);
  }

  @Override public Object put(String key, Object value) {
    return super.put(key, NativeContainerValues.imported(value));
  }
  @Override public void putAll(Map<? extends String, ?> values) {
    for (Map.Entry<? extends String, ?> entry : values.entrySet()) put(entry.getKey(), entry.getValue());
  }

  public boolean hasKey(String key) { return containsKey(key); }
  public boolean isNull(String key) {
    if (!hasKey(key)) throw new NoSuchKeyException(key);
    return get(key) == null;
  }

  private <T> T value(String key, Class<T> type, boolean nullable) {
    Object value = get(key);
    if (!nullable && value == null) throw new NoSuchKeyException(key);
    if (value != null && !type.isInstance(value)) {
      throw new UnexpectedNativeTypeException("Value for " + key + " cannot be cast from "
          + NativeContainerValues.nativeName(value.getClass()) + " to "
          + (type == ReadableArray.class ? "ReadableArray" : NativeContainerValues.nativeName(type)));
    }
    return type.cast(value);
  }

  public String getString(String key) { return value(key, String.class, true); }
  public boolean getBoolean(String key) { return value(key, Boolean.class, false).booleanValue(); }
  public double getDouble(String key) { return value(key, Double.class, false).doubleValue(); }
  public int getInt(String key) { return value(key, Double.class, false).intValue(); }
  public ReadableMap getMap(String key) { return value(key, ReadableMap.class, true); }
  public ReadableArray getArray(String key) { return value(key, ReadableArray.class, true); }
  public ReadableType getType(String key) {
    if (!hasKey(key)) throw new NoSuchKeyException(key);
    return NativeContainerValues.type(get(key));
  }

  public HashMap<String, Object> toHashMap() {
    HashMap<String, Object> result = new HashMap<>();
    for (Map.Entry<String, Object> entry : entrySet()) {
      result.put(entry.getKey(), NativeContainerValues.copied(entry.getValue()));
    }
    return result;
  }

  public ReadableMapKeySetIterator keySetIterator() {
    final String[] keys = keySet().toArray(new String[0]);
    return new ReadableMapKeySetIterator() {
      private int index;
      public boolean hasNextKey() { return index < keys.length; }
      public String nextKey() { return keys[index++]; }
    };
  }

  public Iterator<Map.Entry<String, Object>> getEntryIterator() {
    final String[] keys = keySet().toArray(new String[0]);
    final Object[] values = values().toArray();
    return new Iterator<Map.Entry<String, Object>>() {
      private int index;
      public boolean hasNext() { return index < keys.length; }
      public Map.Entry<String, Object> next() {
        final int at = index++;
        return new Map.Entry<String, Object>() {
          public String getKey() { return keys[at]; }
          public Object getValue() { return values[at]; }
          public Object setValue(Object value) {
            throw new UnsupportedOperationException("Can't set a value while iterating over a ReadableNativeMap");
          }
        };
      }
    };
  }

  @Override public boolean equals(Object other) {
    return other instanceof ReadableMap && super.equals(other);
  }
}
