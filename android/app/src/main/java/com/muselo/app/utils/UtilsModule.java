package com.muselo.app.utils;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Rect;
import android.net.Uri;
import android.net.wifi.WifiInfo;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.util.Log;
import android.view.WindowManager;

import androidx.core.app.LocaleManagerCompat;
import androidx.core.content.ContextCompat;
import androidx.core.content.FileProvider;
import androidx.core.os.LocaleListCompat;

import com.facebook.react.bridge.Arguments;
import com.facebook.react.bridge.Promise;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactContextBaseJavaModule;
import com.facebook.react.bridge.ReactMethod;
import com.facebook.react.bridge.ReadableArray;
import com.facebook.react.bridge.WritableArray;
import com.facebook.react.bridge.WritableMap;
import com.facebook.react.bridge.WritableNativeArray;

import java.io.File;
import java.util.ArrayList;
import java.util.Locale;
import java.util.Objects;

public class UtilsModule extends ReactContextBaseJavaModule {
  private final ReactApplicationContext reactContext;

  private BroadcastReceiver screenReceiver;
  private boolean invalidated;

  UtilsEvent utilsEvent;
  private final Rect startupFrame;

  UtilsModule(ReactApplicationContext reactContext) {
    super(reactContext);
    this.reactContext = reactContext;
    startupFrame = readFrame(reactContext.getCurrentActivity());
    utilsEvent = new UtilsEvent(reactContext);
    registerScreenBroadcastReceiver();
  }

  @Override
  public String getName() {
    return "UtilsModule";
  }

  private void registerScreenBroadcastReceiver() {
    final IntentFilter theFilter = new IntentFilter();
    /** System Defined Broadcast */
    theFilter.addAction(Intent.ACTION_SCREEN_ON);
    theFilter.addAction(Intent.ACTION_SCREEN_OFF);

    BroadcastReceiver screenOnOffReceiver = new BroadcastReceiver() {
      @Override
      public void onReceive(Context context, Intent intent) {
        synchronized (UtilsModule.this) {
          if (invalidated) return;
          String strAction = intent.getAction();

          WritableMap params = Arguments.createMap();

          switch (Objects.requireNonNull(strAction)) {
            case Intent.ACTION_SCREEN_OFF:

              params.putString("state", "OFF");
              utilsEvent.sendEvent(utilsEvent.SCREEN_STATE, params);
              break;
            case Intent.ACTION_SCREEN_ON:
              params.putString("state", "ON");
              utilsEvent.sendEvent(utilsEvent.SCREEN_STATE, params);
              break;
          }
        }
      }
    };

    ContextCompat.registerReceiver(reactContext, screenOnOffReceiver, theFilter, ContextCompat.RECEIVER_NOT_EXPORTED);
    screenReceiver = screenOnOffReceiver;
  }

  @Override
  public synchronized void invalidate() {
    if (invalidated) return;
    invalidated = true;
    BroadcastReceiver receiver = screenReceiver;
    screenReceiver = null;
    if (receiver != null) reactContext.unregisterReceiver(receiver);
    super.invalidate();
  }

  @ReactMethod
  public void exitApp() {

    Activity currentActivity = reactContext.getCurrentActivity();
    Log.d("Utils", "Exit app...");
    if (currentActivity == null) {
      Log.d("Utils", "killProcess");
      android.os.Process.killProcess(android.os.Process.myPid());
    } else {
      currentActivity.finishAndRemoveTask();
      System.exit(0);
    }
  }

  @ReactMethod
  public void formatLogTime(Double milliseconds, Promise promise) {
    promise.resolve(LogTimeFormatter.format(milliseconds.longValue()));
  }

  /** Port-only: lets Dart choose the platform overscroll (stretch is API 31+). */
  @ReactMethod
  public void getSdkInt(Promise promise) {
    promise.resolve(Build.VERSION.SDK_INT);
  }

  @ReactMethod
  public void getSupportedAbis(Promise promise) {
    WritableArray array = new WritableNativeArray();
    for (String abi : Build.SUPPORTED_ABIS) {
      array.pushString(abi);
    }
    promise.resolve(array);
  }

  @ReactMethod
  public void installApk(String filePath, String fileProviderAuthority, Promise promise) {
    File file = new File(filePath);
    if (!file.exists()) {
      Log.e("Utils", "installApk: file doe snot exist '" + filePath + "'");
      promise.reject("Utils", "installApk: file doe snot exist '" + filePath + "'");
      return;
    }

    Uri contentUri;
    try {
      contentUri = FileProvider.getUriForFile(getReactApplicationContext(), fileProviderAuthority, file);
    } catch (Exception e) {
      Log.e("Utils", "installApk exception with authority name '" + fileProviderAuthority + "'", e);
      promise.reject("Utils", "installApk exception with authority name '" + fileProviderAuthority + "'");
      return;
    }
    Intent installApp = new Intent(Intent.ACTION_INSTALL_PACKAGE);
    installApp.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
    installApp.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
    installApp.setData(contentUri);
    installApp.putExtra(Intent.EXTRA_INSTALLER_PACKAGE_NAME, reactContext.getApplicationInfo().packageName);
    reactContext.startActivity(installApp);
    promise.resolve(null);
  }

  @ReactMethod
  public void screenkeepAwake() {
    final Activity activity = getCurrentActivity();

    if (activity != null) {
      activity.runOnUiThread(() -> {
        activity.getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
      });
    }
  }

  @ReactMethod
  public void screenUnkeepAwake() {
    final Activity activity = getCurrentActivity();

    if (activity != null) {
      activity.runOnUiThread(() -> {
        activity.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
      });
    }
  }

  /**
   Gets the device's WiFi interface IP address
   @return device's WiFi IP if connected to WiFi, else '0.0.0.0'; null on error
   */
  @ReactMethod
  public void getWIFIIPV4Address(final Promise promise) throws Exception {
    WifiManager wifi = (WifiManager) reactContext.getApplicationContext().getSystemService(Context.WIFI_SERVICE);
    new Thread(new Runnable() {
      public void run() {
        try {
          WifiInfo info = wifi.getConnectionInfo();
          int ipAddress = info.getIpAddress();
          @SuppressLint("DefaultLocale") String stringip = String.format("%d.%d.%d.%d", (ipAddress & 0xff), (ipAddress >> 8 & 0xff),
            (ipAddress >> 16 & 0xff), (ipAddress >> 24 & 0xff));
          promise.resolve(stringip);
        }catch (Exception e) {
          promise.resolve(null);
        }
      }
    }).start();
  }

  @ReactMethod
  public void getDeviceName(final Promise promise) {
    String manufacturer = Build.MANUFACTURER;
    String model = Build.MODEL;
    if (model.startsWith(manufacturer)) {
      promise.resolve(capitalize(model));
    } else {
      promise.resolve(capitalize(manufacturer) + " " + model);
    }
  }
  private String capitalize(String s) {
    if (s == null || s.isEmpty()) {
      return "";
    }
    char first = s.charAt(0);
    if (Character.isUpperCase(first)) {
      return s;
    } else {
      return Character.toUpperCase(first) + s.substring(1);
    }
  }

  @ReactMethod
  public void isNotificationsEnabled(final Promise promise) {
    new Thread(() -> {
      boolean enabled = NotificationPermissionUtil.isNotificationsEnabled(
        reactContext.getApplicationContext());
      promise.resolve(enabled);
    }).start();
  }

  @ReactMethod
  public void openNotificationPermissionActivity(Promise promise) {
    new Thread(() -> {
      boolean result = NotificationPermissionUtil.openNotificationPermissionActivity(
        reactContext.getApplicationContext());
      promise.resolve(result);
    }).start();
  }

  @ReactMethod
  public void shareText(String shareTitle, String title, String text) {
    Intent shareIntent = new Intent(Intent.ACTION_SEND);
    shareIntent.setType("text/plain");
    shareIntent.putExtra(Intent.EXTRA_TEXT,text);
    shareIntent.putExtra(Intent.EXTRA_SUBJECT, title);
    Objects.requireNonNull(reactContext.getCurrentActivity()).startActivity(Intent.createChooser(shareIntent, shareTitle));
  }

  // 通过系统分享面板把本机文件发送给其他应用。文件经 FileProvider 以 content:// 授予临时读取权限。
  @ReactMethod
  public void shareFiles(String dialogTitle, String mimeType, ReadableArray filePaths) {
    String authority = reactContext.getPackageName() + ".provider";
    ArrayList<Uri> uris = new ArrayList<>();
    for (int i = 0; i < filePaths.size(); i++) {
      String path = filePaths.getString(i);
      if (path == null) continue;
      File file = new File(path);
      if (!file.exists()) continue;
      try {
        uris.add(FileProvider.getUriForFile(reactContext, authority, file));
      } catch (IllegalArgumentException e) {
        Log.e("Utils", "shareFiles: cannot expose '" + path + "' via FileProvider", e);
      }
    }
    if (uris.isEmpty()) return;
    String type = (mimeType == null || mimeType.isEmpty()) ? "*/*" : mimeType;
    Intent shareIntent;
    if (uris.size() == 1) {
      shareIntent = new Intent(Intent.ACTION_SEND);
      shareIntent.putExtra(Intent.EXTRA_STREAM, uris.get(0));
    } else {
      shareIntent = new Intent(Intent.ACTION_SEND_MULTIPLE);
      shareIntent.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris);
    }
    shareIntent.setType(type);
    shareIntent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
    Activity activity = reactContext.getCurrentActivity();
    if (activity == null) return;
    Intent chooser = Intent.createChooser(shareIntent, (dialogTitle == null || dialogTitle.isEmpty()) ? null : dialogTitle);
    chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
    activity.startActivity(chooser);
  }

  @ReactMethod
  public void getSystemLocales(Promise promise) {
    Locale locale = null;
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
      LocaleListCompat list = LocaleManagerCompat.getSystemLocales(reactContext);
      if (!list.isEmpty()) {
        locale = list.get(0);
      } else {
        promise.resolve(null);
        return;
      }
    } else {
      locale = Locale.getDefault();
    }
    if (locale == null) {
      promise.resolve("");
      return;
    }

    String language = locale.getLanguage();
    String country = locale.getCountry();
    String localeStr;

    if (!country.isEmpty()) {
      localeStr = language.toLowerCase() + "_" + country.toLowerCase();
    } else {
      localeStr = language.toLowerCase();
    }

    promise.resolve(localeStr);
  }

  @ReactMethod
  public void getWindowLayoutSnapshot(Promise promise) {
    android.content.res.Resources resources = reactContext.getApplicationContext().getResources();
    android.util.DisplayMetrics metrics = resources.getDisplayMetrics();
    WritableMap params = Arguments.createMap();
    params.putInt("width", metrics.widthPixels);
    params.putInt("height", metrics.heightPixels);
    params.putDouble("density", metrics.density);
    params.putDouble("fontScale", resources.getConfiguration().fontScale);
    Rect frame = new Rect();
    Activity activity = getCurrentActivity();
    if (activity != null) activity.getWindow().getDecorView().getWindowVisibleDisplayFrame(frame);
    params.putInt("frameWidth", frame.width());
    params.putInt("frameHeight", frame.height());
    promise.resolve(params);
  }

  @ReactMethod
  public void getStatusBarHeight(Promise promise) {
    int resourceId = reactContext.getResources().getIdentifier("status_bar_height", "dimen", "android");
    float height = resourceId > 0
        ? reactContext.getResources().getDimensionPixelSize(resourceId)
            / reactContext.getResources().getDisplayMetrics().density
        : 0;
    promise.resolve((double) height);
  }

  @ReactMethod
  public void getWindowSize(Promise promise) {
    resolveFrame(readFrame(reactContext.getCurrentActivity()), promise);
  }

  @ReactMethod
  public void getStartupWindowSize(Promise promise) {
    resolveFrame(startupFrame, promise);
  }

  private static Rect readFrame(Activity activity) {
    Rect rect = new Rect();
    if (activity != null) activity.getWindow().getDecorView().getWindowVisibleDisplayFrame(rect);
    return rect;
  }

  private static void resolveFrame(Rect rect, Promise promise) {
    WritableMap params = Arguments.createMap();
    params.putInt("width", rect.width());
    params.putInt("height", rect.height());
    promise.resolve(params);
  }

  @ReactMethod
  public void isIgnoringBatteryOptimization(Promise promise) {
    new Thread(() -> {
      boolean result = BatteryOptimizationUtil.isIgnoringBatteryOptimization(
        reactContext.getApplicationContext(),
        reactContext.getPackageName()
      );
      promise.resolve(result);
    }).start();
  }

  @ReactMethod
  public void requestIgnoreBatteryOptimization(Promise promise) {
    new Thread(() -> {
      try {
        boolean result = BatteryOptimizationUtil.requestIgnoreBatteryOptimization(
          reactContext.getApplicationContext(),
          reactContext.getPackageName()
        );
        promise.resolve(result);
      } catch (Exception e) {
        promise.reject("ERROR", e);
      }
    }).start();
  }
}
