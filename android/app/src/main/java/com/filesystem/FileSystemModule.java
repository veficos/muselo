package com.filesystem;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.Intent;
import android.content.UriPermission;
import android.net.Uri;
import android.os.Bundle;
import android.util.Log;

import androidx.annotation.NonNull;
import androidx.documentfile.provider.DocumentFile;

import com.facebook.react.bridge.ActivityEventListener;
import com.facebook.react.bridge.Arguments;
import com.facebook.react.bridge.Promise;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactContextBaseJavaModule;
import com.facebook.react.bridge.ReactMethod;
import com.facebook.react.bridge.ReadableArray;
import com.facebook.react.bridge.ReadableMap;
import com.facebook.react.bridge.WritableArray;
import com.facebook.react.bridge.WritableMap;
import com.facebook.react.module.annotations.ReactModule;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.Callable;

@ReactModule(name = FileSystemModule.NAME)
public class FileSystemModule extends ReactContextBaseJavaModule {
  public static final String NAME = "FileSystemModule";
  private final ReactApplicationContext reactContext;
  ActivityEventListener activityEventListener;
  private final int REQUEST_CODE = 27867;

  FileSystemModule(ReactApplicationContext reactContext) {
    super(reactContext);
    this.reactContext = reactContext;
  }

  @Override
  @NonNull
  public String getName() {
    return NAME;
  }

  @ReactMethod
  public void getPersistedUriPermissions(Promise promise) {
    // https://github.com/ammarahm-ed/react-native-scoped-storage/blob/a33b2078379e250eb18428fcb69ba8e477adfece/android/src/main/java/com/ammarahmed/scopedstorage/RNScopedStorageModule.java#L378
    List<UriPermission> uriList = reactContext.getContentResolver().getPersistedUriPermissions();
    WritableArray array = Arguments.createArray();
    if (uriList.size() != 0) {
      for (UriPermission uriPermission : uriList) {
        array.pushString(uriPermission.getUri().toString());
      }
    }
    promise.resolve(array);
  }

  @ReactMethod
  public void releasePersistableUriPermission(String uri) {
    // https://github.com/ammarahm-ed/react-native-scoped-storage/blob/a33b2078379e250eb18428fcb69ba8e477adfece/android/src/main/java/com/ammarahmed/scopedstorage/RNScopedStorageModule.java#L393
    Uri uriToRevoke = Uri.parse(uri);
    final int takeFlags = (Intent.FLAG_GRANT_READ_URI_PERMISSION
      | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
    reactContext.getContentResolver().releasePersistableUriPermission(uriToRevoke, takeFlags);
  }

  @ReactMethod
  public void openDocumentTree(final boolean persist, final Promise promise) {
    // https://github.com/ammarahm-ed/react-native-scoped-storage/blob/a33b2078379e250eb18428fcb69ba8e477adfece/android/src/main/java/com/ammarahmed/scopedstorage/RNScopedStorageModule.java#L196
    try {
      Intent intent = new Intent();
      intent.setAction(Intent.ACTION_OPEN_DOCUMENT_TREE);

      if (activityEventListener != null) reactContext.removeActivityEventListener(activityEventListener);
      activityEventListener = new ActivityEventListener() {
        @SuppressLint("WrongConstant")
        @Override
        public void onActivityResult(Activity activity, int requestCode, int resultCode, Intent data) {
          if (requestCode != REQUEST_CODE) promise.reject("-1", "open document failed, code: " + requestCode);
          else if (resultCode == Activity.RESULT_CANCELED) promise.resolve(null);
          else if (resultCode != Activity.RESULT_OK) promise.reject("-1", "open document result failed: " + resultCode);
          else {
            if (data == null) promise.reject("-1", "data is null.");
            else {
              Uri uri = data.getData();
              if (uri == null) promise.reject("-1", "uri is null.");
              else {
                if (persist) {
                  final int takeFlags = data.getFlags()
                    & (Intent.FLAG_GRANT_READ_URI_PERMISSION
                    | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);

                  reactContext.getContentResolver().takePersistableUriPermission(uri, takeFlags);
                }
                DocumentFile dir = DocumentFile.fromTreeUri(reactContext, uri);
                if (dir == null) promise.reject("-1", "dir uri is null.");
                else promise.resolve(Utils.buildDocumentFile(dir));
              }
            }
          }
          reactContext.removeActivityEventListener(activityEventListener);
          activityEventListener = null;
        }

        @Override
        public void onNewIntent(Intent intent) {

        }
      };

      reactContext.addActivityEventListener(activityEventListener);
      Objects.requireNonNull(reactContext.getCurrentActivity()).startActivityForResult(intent, REQUEST_CODE);

    } catch (Exception e) {
      promise.reject("ERROR", e.getMessage());
    }
  }

  @ReactMethod
  public void openDocument(ReadableMap options, final Promise promise) {
    Bundle bundle = Arguments.toBundle(options);
    if (bundle == null) {
      promise.reject("-1", "options is null");
      return;
    }
    ReadableArray mimeTypesArr = options.getArray("mimeTypes");
    String[] mimeTypes;
    if (mimeTypesArr == null) {
      ReadableArray extTypesArr = options.getArray("extTypes");
      if (extTypesArr == null || extTypesArr.size() < 1) mimeTypes = new String[]{"*/*"};
      else {
        ArrayList<Object> extTypes = extTypesArr.toArrayList();
        ArrayList<String> mt = new ArrayList<>();
        for (Object e: extTypes) {
          String mime = Utils.getMimeTypeFromExt((String) e);
          if (mime != null) mt.add(mime);
        }
        mimeTypes = mt.size() > 0 ? mt.toArray(new String[0]) : new String[]{"*/*"};
      }
    } else mimeTypes = mimeTypesArr.toArrayList().toArray(new String[0]);

    boolean isMultiSelect = bundle.getBoolean("multi", false);
    String toPath = bundle.getString("toPath", null);
    String encoding = bundle.getString("encoding", "utf8");
    Log.d("FileSystem", "openDocument mimeTypes: " + Arrays.toString(mimeTypes));
    // https://github.com/ammarahm-ed/react-native-scoped-storage/blob/a33b2078379e250eb18428fcb69ba8e477adfece/android/src/main/java/com/ammarahmed/scopedstorage/RNScopedStorageModule.java#L312
    try {
      Intent intent = new Intent();
      intent.setAction(Intent.ACTION_OPEN_DOCUMENT);
      intent.addCategory(Intent.CATEGORY_OPENABLE);
      if (mimeTypes.length == 1) {
        intent.setType(mimeTypes[0]);
      } else {
        intent.setType("*/*");
        intent.putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes);
      }
      if (isMultiSelect) intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);


      if (activityEventListener != null) reactContext.removeActivityEventListener(activityEventListener);
      activityEventListener = new ActivityEventListener() {
        @Override
        public void onActivityResult(Activity activity, int requestCode, int resultCode, Intent data) {
          if (requestCode != REQUEST_CODE) promise.reject("-1", "open document failed, code: " + requestCode);
          else if (resultCode == Activity.RESULT_CANCELED) promise.resolve(null);
          else if (resultCode != Activity.RESULT_OK) promise.reject("-1", "open document result failed: " + resultCode);
          else {
            if (data == null) promise.reject("-1", "data is null.");
            else {
              Uri uri = data.getData();
              if (uri == null) promise.reject("-1", "uri is null.");
              else {
                DocumentFile fileUri = DocumentFile.fromSingleUri(reactContext, uri);
                if (fileUri == null) promise.reject("-1", "file uri is null.");
                else {
                  WritableMap params = Utils.buildDocumentFile(fileUri);
                  Callable<Object> callable;
                  if (toPath == null) callable = new Callables.ReadFile(reactContext, fileUri.getUri().toString(), encoding);
                  else {
                    String path = toPath + "/" + fileUri.getName();
                    Log.d("FileSystem", "openDocument toPath: " + path);
                    callable = new Callables.Cp(reactContext, fileUri.getUri().toString(), path);
                    params.putString("data", path);
                  }
                  AsyncTask.TaskRunner taskRunner = new AsyncTask.TaskRunner();
                  try {
                    taskRunner.executeAsync(callable, (Object result) -> {
                      taskRunner.shutdown();
                      if (result instanceof Exception) {
                        promise.reject("-1", ((Exception) result).getMessage());
                      } else {
                        if (toPath == null) params.putString("data", (String) result);
                        promise.resolve(params);
                      }
                    });
                  } catch (Exception err) {
                    promise.reject("-1", err.getMessage());
                  }
                }
              }
            }
          }
          reactContext.removeActivityEventListener(activityEventListener);
          activityEventListener = null;
        }

        @Override
        public void onNewIntent(Intent intent) {

        }
      };
      reactContext.addActivityEventListener(activityEventListener);
      Objects.requireNonNull(reactContext.getCurrentActivity()).startActivityForResult(intent, REQUEST_CODE);

    } catch (Exception e) {
      promise.reject("ERROR", e.getMessage());
    }
  }
}
