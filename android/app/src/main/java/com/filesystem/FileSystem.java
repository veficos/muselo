package com.filesystem;

import com.facebook.react.bridge.ReactApplicationContext;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

public class FileSystem {
  public static String readFile(ReactApplicationContext reactContext, String path, String encoding) throws IOException {
    try (InputStream inputStream = Utils.createInputStream(reactContext, path);
         ByteArrayOutputStream byteArrayOutputStream = new ByteArrayOutputStream()){
      byte[] buffer = new byte[1024];
      int bytesRead;
      while ((bytesRead = inputStream.read(buffer)) != -1) {
        byteArrayOutputStream.write(buffer, 0, bytesRead);
      }
      return encoding.equals("base64")
        ? Utils.encodeBase64(byteArrayOutputStream.toByteArray())
        : new String(byteArrayOutputStream.toByteArray(), StandardCharsets.UTF_8);
    }
  }

  public static void cp(ReactApplicationContext reactContext, String fromPath, String toPath) throws IOException {
    try (InputStream inputStream = Utils.createInputStream(reactContext, fromPath);
         OutputStream outputStream = Utils.createOutputStream(reactContext, toPath)) {
      byte[] buffer = new byte[1024];
      int length;
      while ((length = inputStream.read(buffer)) > 0) {
        outputStream.write(buffer, 0, length);
      }
    }
  }
}
