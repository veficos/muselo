package com.muselo.app.lyric;

import android.content.Intent;
import android.net.Uri;
import android.provider.Settings;

import com.muselo.app.flutter.ChannelModule;
import com.muselo.app.flutter.ModuleHost;

import java.util.List;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;

/** com.muselo.app/lyricDesktop: the floating desktop lyric window and lyric text events. */
public class LyricModule extends ChannelModule {
  private final LyricEvent lyricEvent = new LyricEvent(this);
  private Lyric lyric;

  private boolean isShowTranslation = false;
  private boolean isShowRoma = false;
  private float playbackRate = 1;

  public LyricModule(BinaryMessenger messenger, ModuleHost host) {
    super(messenger, host, "lyricDesktop");
  }

  // A show in flight already keeps the playback service alive (see ModuleHost).
  @Override protected void beforeCall(MethodCall call) {
    if ("showDesktopLyric".equals(call.method)) host.beginDesktopLyricShow();
  }
  @Override protected void afterCall(MethodCall call) {
    if ("showDesktopLyric".equals(call.method)) host.finishDesktopLyricShow();
  }

  @Override
  public void dispose() {
    Lyric retired = lyric;
    lyric = null;
    if (retired != null) retired.dispose();
    super.dispose();
  }

  private Lyric lyric() {
    if (lyric == null) lyric = new Lyric(host, lyricEvent, isShowTranslation, isShowRoma, playbackRate);
    return lyric;
  }

  @Override
  protected boolean handle(String method, List<?> args, Reply reply) {
    switch (method) {
      case "showDesktopLyric": {
        Map<String, Object> options = map(args, 0);
        Exception failure = lyric().showDesktopLyric(options);
        if (failure != null) reply.error(failure);
        else reply.success(null);
        return true;
      }
      case "hideDesktopLyric":
        if (lyric != null) lyric.hideDesktopLyric();
        break;
      case "setSendLyricTextEvent":
        lyric().setSendLyricTextEvent(bool(args, 0));
        break;
      case "setLyric":
        if (lyric != null) lyric.setLyric(str(args, 0), str(args, 1), str(args, 2));
        break;
      case "setPlaybackRate":
        playbackRate = (float) num(args, 0);
        if (lyric != null) lyric.setPlaybackRate(playbackRate);
        break;
      case "toggleTranslation":
        isShowTranslation = bool(args, 0);
        if (lyric != null) lyric.toggleTranslation(isShowTranslation);
        break;
      case "toggleRoma":
        isShowRoma = bool(args, 0);
        if (lyric != null) lyric.toggleRoma(isShowRoma);
        break;
      case "play":
        if (lyric != null) lyric.play((int) num(args, 0));
        break;
      case "pause":
        if (lyric != null) lyric.pauseLyric();
        break;
      case "toggleLock":
        if (lyric != null) {
          if (bool(args, 0)) lyric.lockLyric();
          else lyric.unlockLyric();
        }
        break;
      case "setColor":
        if (lyric != null) lyric.setPlayedColor(str(args, 0), str(args, 1), str(args, 2));
        break;
      case "setAlpha":
        if (lyric != null) lyric.setAlpha((float) num(args, 0));
        break;
      case "setTextSize":
        if (lyric != null) lyric.setTextSize((float) num(args, 0));
        break;
      case "setMaxLineNum":
        if (lyric != null) lyric.setMaxLineNum((int) num(args, 0));
        break;
      case "setSingleLine":
        if (lyric != null) lyric.setSingleLine(bool(args, 0));
        break;
      case "setShowToggleAnima":
        if (lyric != null) lyric.setShowToggleAnima(bool(args, 0));
        break;
      case "setWidth":
        if (lyric != null) lyric.setWidth((int) num(args, 0));
        break;
      case "setLyricTextPosition":
        if (lyric != null) lyric.setLyricTextPosition(str(args, 0), str(args, 1));
        break;
      case "checkOverlayPermission":
        if (!Settings.canDrawOverlays(host.context)) {
          reply.error("EUNSPECIFIED", "Permission denied");
          return true;
        }
        break;
      case "openOverlayPermissionActivity":
        if (!Settings.canDrawOverlays(host.context)) {
          Intent intent = new Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
              Uri.parse("package:" + host.context.getPackageName()));
          host.startActivityForResult(intent, 1);
        }
        break;
      default:
        return false;
    }
    reply.success(null);
    return true;
  }
}
