package com.muselo.app.flutter;

import android.content.Context;
import android.content.ContentResolver;
import android.database.Cursor;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.provider.DocumentsContract;
import android.provider.OpenableColumns;
import android.webkit.MimeTypeMap;
import androidx.documentfile.provider.DocumentFile;


import java.io.*;
import java.util.*;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * 文件系统通道 com.muselo.app/fileSystem：同时支持普通文件路径与 SAF content:// URI。
 * 除 getExternalStoragePaths 外，所有操作在单线程 io 执行器上串行执行，结果切回主线程；
 * close 之后到达的结果被丢弃。
 *
 * 约束：SAF 路径始终保持为 document URI，绝不能把 provider URI 猜测转换成文件系统路径。
 */
public final class FileSystemChannel {
  // 每个 messenger 只认最新创建的实例；旧实例 close 时不会摘掉新实例的 handler。
  private static final java.util.Map<BinaryMessenger, java.lang.ref.WeakReference<FileSystemChannel>> owners = new java.util.WeakHashMap<>();
  private final BinaryMessenger messenger;
  private final MethodChannel channel;
  private volatile boolean closed;

  private final Context context;
  private final ContentResolver resolver;
  private final Handler main = new Handler(Looper.getMainLooper());
  private final ExecutorService io = Executors.newSingleThreadExecutor();

  public FileSystemChannel(Context context, BinaryMessenger messenger) {
    this.context = context.getApplicationContext();
    resolver = this.context.getContentResolver();
    this.messenger = messenger;
    channel = new MethodChannel(messenger, "com.muselo.app/fileSystem");
    synchronized (owners) {
      owners.put(messenger, new java.lang.ref.WeakReference<>(this));
      channel.setMethodCallHandler(this::call);
    }
  }

  private synchronized void call(MethodCall call, MethodChannel.Result result) {
    if (closed) { result.error("channel_closed", "File system channel is closed", null); return; }
    if (call.method.equals("getExternalStoragePaths")) {
      result.success(ExternalStoragePaths.getExternalStoragePaths(context));
      return;
    }
    io.execute(() -> {
      try {
        Object value = execute(call);
        complete(() -> result.success(value));
      } catch (Exception e) {
        String message = e.getMessage();
        complete(() -> result.error("-1", message == null ? "Error not specified." : message, null));
      }
    });
  }

  private void complete(Runnable response) {
    main.post(() -> { if (!closed) response.run(); });
  }

  public synchronized void close() {
    if (closed) return;
    closed = true;
    synchronized (owners) {
      java.lang.ref.WeakReference<FileSystemChannel> current = owners.get(messenger);
      if (current != null && current.get() == this) {
        channel.setMethodCallHandler(null);
        owners.remove(messenger);
      }
    }
    io.shutdown();
  }

  private static String arg(MethodCall call, String key) {
    String value = call.argument(key);
    if (value == null) throw new IllegalArgumentException("Missing " + key);
    return value;
  }

  private Object execute(MethodCall call) throws Exception {
    switch (call.method) {
      case "stat": return publicStat(arg(call, "path"));
      case "exists": {
        String path = arg(call, "path");
        if (!path.startsWith("content://")) return parsePathToFile(path).exists();
        DocumentFile file = metadataDocument(path);
        return file == null ? parsePathToFile(path).exists() : file.exists();
      }
      case "readDir": {
        String path = arg(call, "path");
        if (!path.startsWith("content://")) {
          File directory = new File(path);
          if (!directory.canRead()) throw new IOException("Permission denied: " + path);
          List<Map<String, Object>> entries = new ArrayList<>();
          File[] children = directory.listFiles();
          if (children != null) for (File child : children) entries.add(localStat(child));
          return entries;
        }
        DocumentFile directory = metadataDocument(path);
        List<Map<String, Object>> entries = new ArrayList<>();
        if (directory == null) {
          File local = parsePathToFile(path);
          if (!local.canRead()) throw new IOException("permission denied");
          File[] children = local.listFiles();
          if (children != null) for (File child : children) entries.add(localStat(child));
        } else {
          if (!directory.canRead()) throw new IOException("permission denied");
          for (DocumentFile child : directory.listFiles()) entries.add(documentInfo(child));
        }
        return entries;
      }
      case "readBytes": {
        try (InputStream in = input(arg(call, "path")); ByteArrayOutputStream out = new ByteArrayOutputStream()) {
          copy(in, out); return out.toByteArray();
        }
      }
      case "writeBytes": {
        byte[] bytes = call.argument("bytes");
        if (bytes == null) throw new IllegalArgumentException("Missing bytes");
        try (OutputStream out = output(arg(call, "path"), Boolean.TRUE.equals(call.argument("append")))) { out.write(bytes); }
        return null;
      }
      case "mkdir": return resolve(arg(call, "path"), true, true).toString();
      // 同时支持规范的 document URI，以及 tree/document URI 后接子文件名的形式。
      case "unlink": {
        String path = arg(call, "path");
        if (!path.startsWith("content://")) throw new IOException("Expected content URI");
        Uri uri = Uri.parse(path);
        List<String> segments = uri.getPathSegments();
        if (segments.isEmpty()) return null;
        DocumentFile target;
        if (!"tree".equals(segments.get(0))) {
          target = DocumentFile.fromSingleUri(context, uri);
        } else if (segments.size() == 2) {
          target = DocumentFile.fromTreeUri(context, uri);
        } else {
          if (segments.size() < 3 || (segments.size() == 3 && "document".equals(segments.get(2)))) return null;
          Uri exact;
          try { exact = resolve(path, false, false); }
          catch (FileNotFoundException missing) { return null; }
          target = DocumentFile.fromSingleUri(context, exact);
          if (target != null) target.delete();
          return null;
        }
        if (target != null) deleteRequestedDocument(target);
        return null;
      }
      case "rename": {
        Uri uri = resolve(arg(call, "path"), false, false);
        Uri renamed = DocumentsContract.renameDocument(resolver, uri, arg(call, "name"));
        if (renamed == null) throw new IOException("Rename failed");
        return renamed.toString();
      }
      case "copy":
      case "move": {
        String from = arg(call, "from"), to = arg(call, "to");
        try (InputStream in = input(from); OutputStream out = output(to, false)) { copy(in, out); }
        if (call.method.equals("move")) {
          if (from.startsWith("content://")) {
            if (!DocumentsContract.deleteDocument(resolver, resolve(from, false, false))) throw new IOException("Source removal failed");
          } else if (!new File(from).delete()) throw new IOException("Source removal failed");
        }
        return null;
      }
      default: throw new IllegalArgumentException("Unknown file operation: " + call.method);
    }
  }

  private void deleteRequestedDocument(DocumentFile file) throws IOException {
    if (file.isDirectory()) {
      if (!file.canRead()) throw new IOException("permission denied");
      for (DocumentFile child : file.listFiles()) deleteRequestedDocument(child);
    }
    file.delete();
  }

  /**
   * 把 tree URI 后面追加的子路径逐段解析成真实的 document URI；非 tree URI 原样返回。
   * [create] 为 true 时按需创建缺失的段（中间段与 [directory] 为 true 时建目录）。
   */
  private Uri resolve(String path, boolean create, boolean directory) throws IOException {
    Uri uri = Uri.parse(path);
    if (!DocumentsContract.isTreeUri(uri)) return uri;
    List<String> segments = uri.getPathSegments();
    boolean document = segments.size() >= 4 && segments.get(2).equals("document");
    int baseLength = document ? 4 : 2;
    Uri base = uri.buildUpon().path(null).build();
    Uri.Builder builder = base.buildUpon();
    for (int i = 0; i < baseLength; i++) builder.appendPath(segments.get(i));
    base = builder.build();
    String id = document ? DocumentsContract.getDocumentId(base) : DocumentsContract.getTreeDocumentId(base);
    Uri current = DocumentsContract.buildDocumentUriUsingTree(base, id);
    for (int i = baseLength; i < segments.size(); i++) {
      String name = segments.get(i);
      if (name.isEmpty() || name.equals(".") || name.equals("..")) throw new IOException("Invalid child name");
      Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(current, DocumentsContract.getDocumentId(current));
      Uri found = null;
      try (Cursor c = resolver.query(children, new String[]{DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME}, null, null, null)) {
        if (c != null) while (c.moveToNext()) if (name.equals(c.getString(1))) {
          found = DocumentsContract.buildDocumentUriUsingTree(current, c.getString(0)); break;
        }
      }
      if (found == null && create) {
        String type = directory || i < segments.size() - 1 ? DocumentsContract.Document.MIME_TYPE_DIR : mime(name);
        found = DocumentsContract.createDocument(resolver, current, type, name);
        if (found != null) {
          String createdName = null;
          try (Cursor c = resolver.query(found, new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (c != null && c.moveToFirst()) createdName = c.getString(0);
          }
          // 部分 provider 创建时会改名（例如追加后缀），这里改回请求的名字，失败则报错。
          if (createdName != null && !name.equals(createdName)) {
            Uri renamed = DocumentsContract.renameDocument(resolver, found, name);
            if (renamed == null) throw new IOException("Provider changed file name: " + createdName);
            found = renamed;
          }
        }
      }
      if (found == null) throw new FileNotFoundException(path);
      current = found;
    }
    return current;
  }

  private DocumentFile metadataDocument(String path) {
    try {
      Uri uri = Uri.parse(path);
      return "tree".equals(uri.getPathSegments().get(0))
          ? DocumentFile.fromTreeUri(context, uri) : DocumentFile.fromSingleUri(context, uri);
    } catch (Exception ignored) {
      return null;
    }
  }

  /** content URI 能解析成 DocumentFile 时返回其信息，否则按本地路径 stat。 */
  private Map<String, Object> publicStat(String path) {
    DocumentFile file = path.startsWith("content://") ? metadataDocument(path) : null;
    return file == null ? localStat(parsePathToFile(path)) : documentInfo(file);
  }

  private static Map<String, Object> documentInfo(DocumentFile file) {
    Map<String, Object> info = new HashMap<>();
    info.put("path", file.getUri().toString());
    info.put("name", file.getName());
    info.put("isDirectory", file.isDirectory());
    boolean isFile = file.isFile();
    info.put("isFile", isFile);
    info.put("mimeType", isFile ? file.getType() : null);
    info.put("size", isFile ? file.length() : 0L);
    info.put("lastModified", file.lastModified());
    info.put("canRead", file.canRead());
    return info;
  }

  private static Map<String, Object> localStat(File file) {
    boolean isFile = file.isFile();
    String name = file.getName();
    int dot = name.lastIndexOf('.');
    String extension = dot >= 0 && dot < name.length() - 1 ? name.substring(dot + 1) : "";
    Map<String, Object> info = new HashMap<>();
    info.put("name", name); info.put("path", file.getAbsolutePath());
    info.put("isDirectory", file.isDirectory()); info.put("isFile", isFile);
    info.put("size", isFile ? file.length() : 0L);
    info.put("lastModified", file.lastModified()); info.put("canRead", file.canRead());
    info.put("mimeType", isFile ? MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) : null);
    return info;
  }

  private static String mime(String name) {
    int dot = name.lastIndexOf('.');
    String value = dot < 0 ? null : MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substring(dot + 1).toLowerCase(Locale.ROOT));
    return value == null ? "application/octet-stream" : value;
  }
  /** 把 file:// 等带 scheme 的路径取出 path 部分；解析失败时按原字符串当本地路径。 */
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

  private InputStream input(String path) throws IOException {
    InputStream in = path.startsWith("content://") ? resolver.openInputStream(resolve(path, false, false)) : new FileInputStream(parsePathToFile(path));
    if (in == null) throw new FileNotFoundException(path);
    return in;
  }
  private OutputStream output(String path, boolean append) throws IOException {
    if (path.startsWith("content://")) {
      // "wa" 追加，"wt" 截断后写入。
      OutputStream out = resolver.openOutputStream(resolve(path, true, false), append ? "wa" : "wt");
      if (out == null) throw new FileNotFoundException(path);
      return out;
    }
    File file = new File(path), parent = file.getParentFile();
    if (parent != null && !parent.exists() && !parent.mkdirs()) throw new IOException("Cannot create " + parent);
    return new FileOutputStream(file, append);
  }
  private static void copy(InputStream in, OutputStream out) throws IOException {
    byte[] bytes = new byte[64 * 1024];
    int n;
    while ((n = in.read(bytes)) != -1) out.write(bytes, 0, n);
  }
}
