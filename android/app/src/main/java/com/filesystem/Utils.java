package com.filesystem;

import android.net.Uri;
import android.provider.DocumentsContract;
import android.util.Base64;
import android.webkit.MimeTypeMap;

import androidx.documentfile.provider.DocumentFile;

import com.facebook.react.bridge.Arguments;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.WritableMap;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

public class Utils {
  public static boolean isContentUri(String path) {
    return path.startsWith("content://");
  }
  public static String encodeBase64(byte[] data) {
    return new String(Base64.encode(data, Base64.NO_WRAP), StandardCharsets.UTF_8);
  }
  public static WritableMap buildDocumentFile(DocumentFile file) {
    WritableMap fileMap = Arguments.createMap();
    fileMap.putString("path", file.getUri().toString());
    fileMap.putString("name", file.getName());
    fileMap.putBoolean("isDirectory", file.isDirectory());
    boolean isFile = file.isFile();
    fileMap.putBoolean("isFile", isFile);
    if (isFile) {
      fileMap.putString("mimeType", file.getType());
      fileMap.putDouble("size", file.length());
    } else {
      fileMap.putString("mimeType", null);
      fileMap.putDouble("size", 0);
    }
    fileMap.putDouble("lastModified", file.lastModified());
    fileMap.putBoolean("canRead", file.canRead());
    return fileMap;
  }
  public static File parsePathToFile(String path) {
    if (path.contains("://")) {
      try {
        Uri pathUri = Uri.parse(path);
        return new File(pathUri.getPath());
      } catch (Throwable e) {
        return new File(path);
      }
    }
    return new File(path);
  }
  public static InputStream createInputStream(ReactApplicationContext context, String path) throws FileNotFoundException {
    return path.startsWith("content://")
      ? context.getContentResolver().openInputStream(Uri.parse(path))
      : new FileInputStream(parsePathToFile(path));
  }
  public static OutputStream createOutputStream(ReactApplicationContext context, Uri uri, boolean append) throws IOException {
    DocumentFile pFile = DocumentFile.fromSingleUri(context, uri).getParentFile();
    if (pFile != null && !pFile.exists()) pFile.getParentFile().createDirectory(pFile.getName());
    return context.getContentResolver().openOutputStream(uri, append ? "wa" : "w");
  }

  public static OutputStream createOutputStream(File file, boolean append) throws FileNotFoundException {
    File pFile = file.getParentFile();
    if (pFile != null && !pFile.exists()) pFile.mkdirs();
    return new FileOutputStream(file, append);
  }
  public static OutputStream createOutputStream(ReactApplicationContext context, String path, boolean append) throws IOException {
    return isContentUri(path)
      ? createOutputStream(context, createDocumentFileUri(context, path), append)
      : createOutputStream(parsePathToFile(path), append);
  }

  public static OutputStream createOutputStream(ReactApplicationContext context, String path) throws IOException {
    return createOutputStream(context, path, false);
  }
  public static String getMimeTypeFromExt(String ext) {
    MimeTypeMap mime = MimeTypeMap.getSingleton();
    return mime.getMimeTypeFromExtension(ext);
  }
  public static Uri createDocumentFileUri(ReactApplicationContext context, String path) throws IOException {
    Uri uri = null;
    if (Utils.isContentUri(path)) {
      int index = path.lastIndexOf("/");
      String distPath = path.substring(0, index);
      String distName = path.substring(index + 1);
      DocumentFile destinationDirectory = DocumentFile.fromTreeUri(context, Uri.parse(distPath));
      if (!destinationDirectory.exists()) throw new IOException("dest dir not exists.");
      uri = DocumentsContract.createDocument(context.getContentResolver(),
              destinationDirectory.getUri(), "application/octet-stream", distName);
    }
    return uri;
  }
}
