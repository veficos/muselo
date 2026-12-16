package com.facebook.react.bridge;

/** Header iteration required by the original RNFS downloader. */
public interface ReadableMapKeySetIterator {
  boolean hasNextKey();
  String nextKey();
}
