package com.muselo.app.flutter;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Intent;
import android.net.Uri;
import android.nfc.NfcAdapter;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;

/** com.muselo.app/intent: the launch URL, opening URLs and incoming "url" events. */
final class IntentModule extends ChannelModule {
  IntentModule(BinaryMessenger messenger, ModuleHost host) {
    super(messenger, host, "intent");
  }

  static String viewUrl(Intent intent) {
    if (intent == null) return null;
    String action = intent.getAction();
    Uri uri = intent.getData();
    return uri != null && (Intent.ACTION_VIEW.equals(action)
        || NfcAdapter.ACTION_NDEF_DISCOVERED.equals(action)) ? uri.toString() : null;
  }

  void onNewIntent(Intent intent) {
    String url = viewUrl(intent);
    if (url == null) return;
    Map<String, Object> event = new HashMap<>();
    event.put("url", url);
    emit("url", event);
  }

  @Override
  protected boolean handle(String method, List<?> args, Reply reply) {
    switch (method) {
      case "getInitialURL":
        host.whenActivity(() -> {
          Activity activity = host.getActivity();
          reply.success(activity == null ? null : viewUrl(activity.getIntent()));
        });
        return true;
      case "openURL": {
        String url = str(args, 0);
        if (url == null || url.isEmpty()) {
          reply.error("EUNSPECIFIED", "Invalid URL: " + url);
          return true;
        }
        try {
          sendOSIntent(new Intent(Intent.ACTION_VIEW, Uri.parse(url).normalizeScheme()));
          reply.success(true);
        } catch (Exception e) {
          reply.error("EUNSPECIFIED", "Could not open URL '" + url + "': " + e.getMessage());
        }
        return true;
      }
      case "canOpenURL": {
        String url = str(args, 0);
        if (url == null || url.isEmpty()) {
          reply.error("EUNSPECIFIED", "Invalid URL: " + url);
          return true;
        }
        Intent intent = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        reply.success(intent.resolveActivity(host.context.getPackageManager()) != null);
        return true;
      }
      default:
        return false;
    }
  }

  private void sendOSIntent(Intent intent) {
    Activity activity = host.getActivity();
    ComponentName component = intent.resolveActivity(host.context.getPackageManager());
    String other = component != null ? component.getPackageName() : "";
    if (activity == null || !host.context.getPackageName().equals(other)) {
      intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
    }
    if (activity != null) activity.startActivity(intent);
    else host.context.startActivity(intent);
  }
}
