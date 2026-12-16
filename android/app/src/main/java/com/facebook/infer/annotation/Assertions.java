package com.facebook.infer.annotation;

/** Release assertions required by the unchanged RN frame dispatcher. */
public final class Assertions {
  private Assertions() {}

  public static void assertCondition(boolean condition) {
    if (!condition) throw new AssertionError();
  }

  public static <T> T assertNotNull(T value, String message) {
    if (value == null) throw new AssertionError(message);
    return value;
  }

  public static <T> T assertNotNull(T value) {
    return assertNotNull(value, "Expected non-null value");
  }
}
