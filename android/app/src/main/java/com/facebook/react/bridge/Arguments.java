package com.facebook.react.bridge;

import android.os.Bundle;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

public class Arguments {
  public static WritableMap fromBundle(Bundle bundle) {
    if (bundle == null) return null;
    WritableMap map = createMap();
    for (String key : bundle.keySet()) {
      Object value = bundle.get(key);
      if (value instanceof Bundle) value = fromBundle((Bundle) value);
      else if (value != null && value.getClass().isArray()) {
        WritableArray array = createArray();
        for (int i = 0; i < java.lang.reflect.Array.getLength(value); i++) {
          array.add(java.lang.reflect.Array.get(value, i));
        }
        value = array;
      }
      map.put(key, value);
    }
    return map;
  }
  public static WritableMap createMap() { return new WritableMap(); }
  public static WritableArray createArray() { return new WritableArray(); }

  public static WritableArray makeNativeArray(Object array) {
    WritableArray a = new WritableArray();
    if (array instanceof Object[]) for (Object o : (Object[]) array) a.add(o);
    else if (array instanceof List) a.addAll((List<?>) array);
    return a;
  }

  @SuppressWarnings("unchecked")
  public static Bundle toBundle(ReadableMap map) {
    if (map == null) return null;
    Bundle b = new Bundle();
    for (Map.Entry<String, Object> e : map.entrySet()) {
      Object v = e.getValue();
      String k = e.getKey();
      if (v == null) b.putString(k, null);
      else if (v instanceof String) b.putString(k, (String) v);
      else if (v instanceof Boolean) b.putBoolean(k, (Boolean) v);
      else if (v instanceof Number) b.putDouble(k, ((Number) v).doubleValue());
      else if (v instanceof Map) b.putBundle(k, toBundle(new ReadableMap((Map<String, Object>) v)));
      else if (v instanceof List) b.putSerializable(k, toList(new ReadableArray((List<?>) v)));
      else throw new IllegalArgumentException("Could not convert object with key: " + k + ".");
    }
    return b;
  }

  /** Keep the array values and numeric conversion used by React Native 0.73.11. */
  @SuppressWarnings("unchecked")
  public static ArrayList<Object> toList(ReadableArray array) {
    if (array == null) return null;
    ArrayList<Object> list = new ArrayList<>();
    for (Object value : array) {
      if (value == null || value instanceof Boolean || value instanceof String) {
        list.add(value);
      } else if (value instanceof Number) {
        double number = ((Number) value).doubleValue();
        // RN narrows integral array numbers to int, including Java's saturation.
        if (number == Math.rint(number)) list.add((int) number);
        else list.add(number);
      } else if (value instanceof Map) {
        list.add(toBundle(new ReadableMap((Map<String, Object>) value)));
      } else if (value instanceof List) {
        list.add(toList(new ReadableArray((List<?>) value)));
      } else {
        throw new IllegalArgumentException("Could not convert object in array.");
      }
    }
    return list;
  }
}
