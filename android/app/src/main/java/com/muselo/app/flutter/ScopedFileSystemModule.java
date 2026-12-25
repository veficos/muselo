package com.muselo.app.flutter;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.Intent;
import android.content.UriPermission;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.webkit.MimeTypeMap;

import androidx.documentfile.provider.DocumentFile;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;

/** 通道 com.muselo.app/scopedFileSystem：SAF 文件 / 目录选择器，以及持久化的目录授权管理。 */
final class ScopedFileSystemModule extends ChannelModule {
  private static final int REQUEST_CODE = 27867;
  private ModuleHost.ActivityResultListener pending;

  ScopedFileSystemModule(BinaryMessenger messenger, ModuleHost host) {
    super(messenger, host, "scopedFileSystem");
  }

  @Override
  protected boolean handle(String method, List<?> args, Reply reply) throws Exception {
    switch (method) {
      case "getPersistedUriPermissions": {
        List<String> uris = new ArrayList<>();
        for (UriPermission permission : host.context.getContentResolver().getPersistedUriPermissions()) {
          uris.add(permission.getUri().toString());
        }
        reply.success(uris);
        return true;
      }
      case "releasePersistableUriPermission":
        host.context.getContentResolver().releasePersistableUriPermission(Uri.parse(str(args, 0)),
            Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
        reply.success(null);
        return true;
      case "openDocumentTree":
        openDocumentTree(bool(args, 0), reply);
        return true;
      case "openDocument":
        openDocument(map(args, 0), reply);
        return true;
      case "createDocument":
        createDocument(str(args, 0), str(args, 1), (byte[]) args.get(2), reply);
        return true;
      default:
        return false;
    }
  }

  /**
   * 启动选择器并等待结果，结果在 worker 线程回调。同一时间只保留一个待处理请求，新请求会顶替旧监听。
   * 取消时回复 null；[onResult] 只会收到 RESULT_OK 且带 URI 的结果。
   */
  private void startForResult(Intent intent, Reply reply, ModuleHost.ActivityResultListener onResult) {
    Activity activity = host.getActivity();
    if (activity == null) {
      reply.error("ERROR", "No current activity");
      return;
    }
    if (pending != null) host.removeActivityResultListener(pending);
    final ModuleHost.ActivityResultListener[] self = new ModuleHost.ActivityResultListener[1];
    self[0] = (requestCode, resultCode, data) -> {
      if (requestCode != REQUEST_CODE) return false;
      host.removeActivityResultListener(self[0]);
      if (pending == self[0]) pending = null;
      host.execute(() -> {
        try {
          if (resultCode == Activity.RESULT_CANCELED) reply.success(null);
          else if (resultCode != Activity.RESULT_OK) reply.error("-1", "open document result failed: " + resultCode);
          else if (data == null || data.getData() == null) reply.error("-1", "uri is null.");
          else onResult.onActivityResult(requestCode, resultCode, data);
        } catch (Exception e) {
          reply.error("-1", String.valueOf(e.getMessage()));
        }
      });
      return true;
    };
    pending = self[0];
    host.addActivityResultListener(self[0]);
    activity.startActivityForResult(intent, REQUEST_CODE);
  }

  private void openDocumentTree(boolean persist, Reply reply) {
    Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
    startForResult(intent, reply, (code, result, data) -> {
      Uri uri = data.getData();
      if (persist) {
        @SuppressLint("WrongConstant") int flags = data.getFlags()
            & (Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
        host.context.getContentResolver().takePersistableUriPermission(uri, flags);
      }
      DocumentFile dir = DocumentFile.fromTreeUri(host.context, uri);
      if (dir == null) reply.error("-1", "dir uri is null.");
      else reply.success(documentInfo(dir));
      return true;
    });
  }

  /** 打开单个文件：未给 toPath 时以 UTF-8 文本读入 data，否则复制到 toPath 目录并在 data 里返回目标路径。 */
  private void openDocument(Map<String, Object> options, Reply reply) {
    if (options == null) {
      reply.error("-1", "options is null");
      return;
    }
    List<String> mimeTypes = new ArrayList<>();
    Object exts = options.get("extTypes");
    if (exts instanceof List) {
      for (Object ext : (List<?>) exts) {
        String mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(String.valueOf(ext));
        if (mime != null) mimeTypes.add(mime);
      }
    }
    if (mimeTypes.isEmpty()) mimeTypes.add("*/*");
    String toPath = options.get("toPath") instanceof String ? (String) options.get("toPath") : null;

    Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
    intent.addCategory(Intent.CATEGORY_OPENABLE);
    if (mimeTypes.size() == 1) {
      intent.setType(mimeTypes.get(0));
    } else {
      intent.setType("*/*");
      intent.putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toArray(new String[0]));
    }
    startForResult(intent, reply, (code, result, data) -> {
      DocumentFile file = DocumentFile.fromSingleUri(host.context, data.getData());
      if (file == null) {
        reply.error("-1", "file uri is null.");
        return true;
      }
      Map<String, Object> info = documentInfo(file);
      try (InputStream in = host.context.getContentResolver().openInputStream(file.getUri())) {
        if (in == null) throw new IOException("Cannot open " + file.getUri());
        if (toPath == null) {
          ByteArrayOutputStream bytes = new ByteArrayOutputStream();
          copy(in, bytes);
          info.put("data", new String(bytes.toByteArray(), StandardCharsets.UTF_8));
        } else {
          File target = new File(toPath, String.valueOf(file.getName()));
          File parent = target.getParentFile();
          if (parent != null && !parent.exists()) parent.mkdirs();
          try (OutputStream out = new FileOutputStream(target)) { copy(in, out); }
          info.put("data", target.getPath());
        }
      } catch (IOException e) {
        reply.error("-1", String.valueOf(e.getMessage()));
        return true;
      }
      reply.success(info);
      return true;
    });
  }

  /** 系统「另存为」对话框：写入字节并返回 document URI，取消时返回 null；写入失败会删掉已创建的空文档。 */
  private void createDocument(String name, String mimeType, byte[] bytes, Reply reply) {
    Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
    intent.addCategory(Intent.CATEGORY_OPENABLE);
    intent.setType(mimeType == null || mimeType.isEmpty() ? "application/octet-stream" : mimeType);
    intent.putExtra(Intent.EXTRA_TITLE, name);
    startForResult(intent, reply, (code, result, data) -> {
      Uri uri = data.getData();
      try (OutputStream out = host.context.getContentResolver().openOutputStream(uri, "wt")) {
        if (out == null) throw new IOException("Cannot write " + uri);
        out.write(bytes);
      } catch (IOException e) {
        try { DocumentsContract.deleteDocument(host.context.getContentResolver(), uri); }
        catch (Exception ignored) {}
        reply.error("-1", String.valueOf(e.getMessage()));
        return true;
      }
      reply.success(uri.toString());
      return true;
    });
  }

  private static void copy(InputStream in, OutputStream out) throws IOException {
    byte[] buffer = new byte[64 * 1024];
    int read;
    while ((read = in.read(buffer)) > 0) out.write(buffer, 0, read);
  }

  // 数值用 double 传回，与 Dart 侧的 num 解析保持一致。
  private static Map<String, Object> documentInfo(DocumentFile file) {
    Map<String, Object> info = new HashMap<>();
    boolean isFile = file.isFile();
    info.put("path", file.getUri().toString());
    info.put("name", file.getName());
    info.put("isDirectory", file.isDirectory());
    info.put("isFile", isFile);
    info.put("mimeType", isFile ? file.getType() : null);
    info.put("size", isFile ? (double) file.length() : 0.0);
    info.put("lastModified", (double) file.lastModified());
    info.put("canRead", file.canRead());
    return info;
  }
}
