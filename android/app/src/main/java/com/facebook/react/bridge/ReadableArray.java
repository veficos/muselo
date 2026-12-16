package com.facebook.react.bridge;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;

/** RN typed array reads; bridge numbers are imported as doubles. */
public class ReadableArray extends ArrayList<Object> {
  // ReadableNativeArray hashes its imported Object[] by identity.
  private final Object[] cacheIdentity = new Object[0];
  public ReadableArray() { super(); }
  public ReadableArray(Collection<?> values) { if (values != null) addAll(values); }
  @Override public boolean add(Object value) { return super.add(NativeContainerValues.imported(value)); }
  @Override public void add(int index, Object value) { super.add(index, NativeContainerValues.imported(value)); }
  @Override public Object set(int index, Object value) { return super.set(index, NativeContainerValues.imported(value)); }
  @Override public boolean addAll(Collection<?> values) {
    boolean changed = false;
    for (Object value : values) { add(value); changed = true; }
    return changed;
  }
  @Override public boolean addAll(int index, Collection<?> values) {
    int at = index;
    for (Object value : values) add(at++, value);
    return at != index;
  }

  private Object value(int index) {
    if (index < 0 || index >= size()) {
      throw new ArrayIndexOutOfBoundsException("Index " + index + " out of bounds for length " + size());
    }
    return super.get(index);
  }
  public boolean isNull(int index) { return value(index) == null; }
  public boolean getBoolean(int index) { return ((Boolean) value(index)).booleanValue(); }
  public double getDouble(int index) { return ((Double) value(index)).doubleValue(); }
  public int getInt(int index) { return ((Double) value(index)).intValue(); }
  public String getString(int index) { return (String) value(index); }
  public ReadableMap getMap(int index) { return (ReadableMap) value(index); }
  public ReadableArray getArray(int index) { return (ReadableArray) value(index); }
  public ReadableType getType(int index) { return NativeContainerValues.type(value(index)); }

  public ArrayList<Object> toArrayList() {
    ArrayList<Object> result = new ArrayList<>(size());
    for (Object value : this) result.add(NativeContainerValues.copied(value));
    return result;
  }
  @Override public boolean equals(Object other) {
    return other instanceof ReadableArray && Arrays.deepEquals(toArray(), ((ReadableArray) other).toArray());
  }
  @Override public int hashCode() { return cacheIdentity.hashCode(); }
}
