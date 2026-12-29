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

import com.muselo.app.flutter.ChannelModule;
import com.muselo.app.flutter.ModuleHost;

import io.flutter.plugin.common.BinaryMessenger;

import java.io.File;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Locale;
import java.util.Objects;

/** 通道 com.muselo.app/utils：设备信息、分享、权限、屏幕常亮、窗口尺寸，以及亮屏 / 熄屏事件（screen-state）。 */
public class UtilsModule extends ChannelModule {
  private final Context reactContext;

  private BroadcastReceiver screenReceiver;
  private boolean invalidated;

  // 构造时（引擎启动阶段）的窗口可见区域，供 getStartupWindowSize 返回。
  private final Rect startupFrame;

  public UtilsModule(BinaryMessenger messenger, ModuleHost host) {
    super(messenger, host, "utils");
    this.reactContext = host.context;
    startupFrame = readFrame(host.getActivity());
    registerScreenBroadcastReceiver();
  }

  private Activity getCurrentActivity() { return host.getActivity(); }

  @Override
  protected boolean handle(String method, List<?> args, Reply promise) throws Exception {
    switch (method) {
      case "exitApp": exitApp(); promise.success(null); return true;
      case "formatLogTime": promise.success(LogTimeFormatter.format((long) num(args, 0))); return true;
      case "getSdkInt": promise.success(Build.VERSION.SDK_INT); return true;
      case "getSupportedAbis": promise.success(java.util.Arrays.asList(Build.SUPPORTED_ABIS)); return true;
      case "installApk": installApk(str(args, 0), str(args, 1), promise); return true;
      case "screenkeepAwake": setKeepAwake(true); promise.success(null); return true;
      case "screenUnkeepAwake": setKeepAwake(false); promise.success(null); return true;
      case "getWIFIIPV4Address": getWIFIIPV4Address(promise); return true;
      case "getDeviceName": getDeviceName(promise); return true;
      case "isNotificationsEnabled":
        promise.success(NotificationPermissionUtil.isNotificationsEnabled(reactContext));
        return true;
      case "openNotificationPermissionActivity":
        promise.success(NotificationPermissionUtil.openNotificationPermissionActivity(reactContext));
        return true;
      case "shareText": shareText(str(args, 0), str(args, 1), str(args, 2)); promise.success(null); return true;
      case "shareFiles": shareFiles(str(args, 0), str(args, 1), list(args, 2)); promise.success(null); return true;
      case "getSystemLocales": getSystemLocales(promise); return true;
      case "getWindowLayoutSnapshot": getWindowLayoutSnapshot(promise); return true;
      case "getStatusBarHeight": getStatusBarHeight(promise); return true;
      case "getWindowSize": promise.success(frameMap(readFrame(getCurrentActivity()))); return true;
      case "getStartupWindowSize": promise.success(frameMap(startupFrame)); return true;
      case "isIgnoringBatteryOptimization":
        promise.success(BatteryOptimizationUtil.isIgnoringBatteryOptimization(reactContext, reactContext.getPackageName()));
        return true;
      case "requestIgnoreBatteryOptimization":
        promise.success(BatteryOptimizationUtil.requestIgnoreBatteryOptimization(reactContext, reactContext.getPackageName()));
        return true;
      default: return false;
    }
  }

  private void registerScreenBroadcastReceiver() {
    final IntentFilter theFilter = new IntentFilter();
    theFilter.addAction(Intent.ACTION_SCREEN_ON);
    theFilter.addAction(Intent.ACTION_SCREEN_OFF);

    BroadcastReceiver screenOnOffReceiver = new BroadcastReceiver() {
      @Override
      public void onReceive(Context context, Intent intent) {
        synchronized (UtilsModule.this) {
          if (invalidated) return;
          String strAction = intent.getAction();

          Map<String, Object> params = new HashMap<>();

          switch (Objects.requireNonNull(strAction)) {
            case Intent.ACTION_SCREEN_OFF:
              params.put("state", "OFF");
              emit("screen-state", params);
              break;
            case Intent.ACTION_SCREEN_ON:
              params.put("state", "ON");
              emit("screen-state", params);
              break;
          }
        }
      }
    };

    ContextCompat.registerReceiver(reactContext, screenOnOffReceiver, theFilter, ContextCompat.RECEIVER_NOT_EXPORTED);
    screenReceiver = screenOnOffReceiver;
  }

  @Override
  public synchronized void dispose() {
    if (invalidated) return;
    invalidated = true;
    BroadcastReceiver receiver = screenReceiver;
    screenReceiver = null;
    if (receiver != null) reactContext.unregisterReceiver(receiver);
    super.dispose();
  }

  private void exitApp() {

    Activity currentActivity = getCurrentActivity();
    Log.d("Utils", "Exit app...");
    if (currentActivity == null) {
      Log.d("Utils", "killProcess");
      android.os.Process.killProcess(android.os.Process.myPid());
    } else {
      currentActivity.finishAndRemoveTask();
      System.exit(0);
    }
  }

  private void installApk(String filePath, String fileProviderAuthority, Reply promise) {
    File file = new File(filePath);
    if (!file.exists()) {
      Log.e("Utils", "installApk: file doe snot exist '" + filePath + "'");
      promise.error("Utils", "installApk: file doe snot exist '" + filePath + "'");
      return;
    }

    Uri contentUri;
    try {
      contentUri = FileProvider.getUriForFile(reactContext, fileProviderAuthority, file);
    } catch (Exception e) {
      Log.e("Utils", "installApk exception with authority name '" + fileProviderAuthority + "'", e);
      promise.error("Utils", "installApk exception with authority name '" + fileProviderAuthority + "'");
      return;
    }
    Intent installApp = new Intent(Intent.ACTION_INSTALL_PACKAGE);
    installApp.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
    installApp.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
    installApp.setData(contentUri);
    installApp.putExtra(Intent.EXTRA_INSTALLER_PACKAGE_NAME, reactContext.getApplicationInfo().packageName);
    reactContext.startActivity(installApp);
    promise.success(null);
  }

  private void setKeepAwake(boolean keep) {
    final Activity activity = getCurrentActivity();
    if (activity == null) return;
    activity.runOnUiThread(() -> {
      if (keep) activity.getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
      else activity.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
    });
  }

  /** 回复 WiFi 网卡的 IPv4 地址；未连接 WiFi 时为 "0.0.0.0"，出错时为 null。 */
  private void getWIFIIPV4Address(final Reply promise) {
    WifiManager wifi = (WifiManager) reactContext.getApplicationContext().getSystemService(Context.WIFI_SERVICE);
    try {
      WifiInfo info = wifi.getConnectionInfo();
      int ipAddress = info.getIpAddress();
      @SuppressLint("DefaultLocale") String stringip = String.format("%d.%d.%d.%d", (ipAddress & 0xff), (ipAddress >> 8 & 0xff),
        (ipAddress >> 16 & 0xff), (ipAddress >> 24 & 0xff));
      promise.success(stringip);
    } catch (Exception e) {
      promise.success(null);
    }
  }

  private void getDeviceName(final Reply promise) {
    String manufacturer = Build.MANUFACTURER;
    String model = Build.MODEL;
    if (model.startsWith(manufacturer)) {
      promise.success(capitalize(model));
    } else {
      promise.success(capitalize(manufacturer) + " " + model);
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

  private void shareText(String shareTitle, String title, String text) {
    Intent shareIntent = new Intent(Intent.ACTION_SEND);
    shareIntent.setType("text/plain");
    shareIntent.putExtra(Intent.EXTRA_TEXT,text);
    shareIntent.putExtra(Intent.EXTRA_SUBJECT, title);
    Objects.requireNonNull(getCurrentActivity()).startActivity(Intent.createChooser(shareIntent, shareTitle));
  }

  /** 通过系统分享面板把本机文件发给其它应用；文件经 FileProvider 以 content:// 授予临时读权限，不存在的文件跳过。 */
  private void shareFiles(String dialogTitle, String mimeType, List<?> filePaths) {
    String authority = reactContext.getPackageName() + ".provider";
    ArrayList<Uri> uris = new ArrayList<>();
    for (Object item : filePaths) {
      String path = (String) item;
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
    Activity activity = getCurrentActivity();
    if (activity == null) return;
    Intent chooser = Intent.createChooser(shareIntent, (dialogTitle == null || dialogTitle.isEmpty()) ? null : dialogTitle);
    chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
    activity.startActivity(chooser);
  }

  /** 回复系统首选语言，格式为小写的 "language_country" 或 "language"。 */
  private void getSystemLocales(Reply promise) {
    Locale locale = null;
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
      LocaleListCompat list = LocaleManagerCompat.getSystemLocales(reactContext);
      if (!list.isEmpty()) {
        locale = list.get(0);
      } else {
        promise.success(null);
        return;
      }
    } else {
      locale = Locale.getDefault();
    }
    if (locale == null) {
      promise.success("");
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

    promise.success(localeStr);
  }

  private void getWindowLayoutSnapshot(Reply promise) {
    android.content.res.Resources resources = reactContext.getApplicationContext().getResources();
    android.util.DisplayMetrics metrics = resources.getDisplayMetrics();
    Map<String, Object> params = new HashMap<>();
    params.put("width", metrics.widthPixels);
    params.put("height", metrics.heightPixels);
    params.put("density", (double) metrics.density);
    params.put("fontScale", (double) resources.getConfiguration().fontScale);
    Rect frame = new Rect();
    Activity activity = getCurrentActivity();
    if (activity != null) activity.getWindow().getDecorView().getWindowVisibleDisplayFrame(frame);
    params.put("frameWidth", frame.width());
    params.put("frameHeight", frame.height());
    promise.success(params);
  }

  // 单位为 dp（像素 / density）。
  private void getStatusBarHeight(Reply promise) {
    int resourceId = reactContext.getResources().getIdentifier("status_bar_height", "dimen", "android");
    float height = resourceId > 0
        ? reactContext.getResources().getDimensionPixelSize(resourceId)
            / reactContext.getResources().getDisplayMetrics().density
        : 0;
    promise.success((double) height);
  }

  private static Rect readFrame(Activity activity) {
    Rect rect = new Rect();
    if (activity != null) activity.getWindow().getDecorView().getWindowVisibleDisplayFrame(rect);
    return rect;
  }

  private static Map<String, Object> frameMap(Rect rect) {
    Map<String, Object> params = new HashMap<>();
    params.put("width", rect.width());
    params.put("height", rect.height());
    return params;
  }
}
