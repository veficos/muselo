package com.muselo.app.lyric;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.util.Log;

import androidx.core.content.ContextCompat;

import com.muselo.app.flutter.ModuleHost;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * 桌面歌词的播放控制：在 [LyricPlayer] 计时的基础上，把当前行送给悬浮窗 [LyricView]，
 * 和/或以 lyric-line-play 事件发给 Dart。
 *
 * 熄屏时若只有悬浮窗在用（不需要发文本事件），会临时暂停计时以省电；亮屏后补发当前行并恢复。
 * 公开方法与广播回调都对实例加锁，[dispose] 之后的回调直接忽略。
 */
public class Lyric extends LyricPlayer {
  LyricView lyricView = null;
  LyricEvent lyricEvent = null;
  final ModuleHost host;
  final Context reactAppContext;
  private BroadcastReceiver screenReceiver;
  private boolean disposed;

  boolean isRunPlayer = false;
  int lastLine = 0;
  List lines = new ArrayList();
  boolean isShowTranslation;
  boolean isShowRoma;
  boolean isShowLyricView = false;
  boolean isSendLyricTextEvent = false;
  boolean isScreenOff = false;
  String lyricText = "";
  String translationText = "";
  String romaLyricText = "";

  Lyric(ModuleHost host, LyricEvent lyricEvent, boolean isShowTranslation, boolean isShowRoma, float playbackRate) {
    this.host = host;
    this.reactAppContext = host.context;
    this.lyricEvent = lyricEvent;
    this.isShowTranslation = isShowTranslation;
    this.isShowRoma = isShowRoma;
    this.playbackRate = playbackRate;
    registerScreenBroadcastReceiver();
  }

  private void registerScreenBroadcastReceiver() {
    final IntentFilter theFilter = new IntentFilter();
    theFilter.addAction(Intent.ACTION_SCREEN_ON);
    theFilter.addAction(Intent.ACTION_SCREEN_OFF);

    BroadcastReceiver screenOnOffReceiver = new BroadcastReceiver() {
      @Override
      public void onReceive(Context context, Intent intent) {
        synchronized (Lyric.this) {
          if (disposed) return;
          String strAction = intent.getAction();

          switch (Objects.requireNonNull(strAction)) {
            case Intent.ACTION_SCREEN_OFF:
              Log.d("Lyric", "ACTION_SCREEN_OFF");
              handleScreenOff();
              break;
            case Intent.ACTION_SCREEN_ON:
              Log.d("Lyric", "ACTION_SCREEN_ON");
              handleScreenOn();
              break;
          }
        }
      }
    };

    ContextCompat.registerReceiver(reactAppContext, screenOnOffReceiver, theFilter, ContextCompat.RECEIVER_NOT_EXPORTED);
    screenReceiver = screenOnOffReceiver;
  }

  @Override
  public synchronized void dispose() {
    if (disposed) return;
    disposed = true;
    isRunPlayer = false;
    isShowLyricView = false;
    isSendLyricTextEvent = false;
    super.dispose();
    BroadcastReceiver receiver = screenReceiver;
    screenReceiver = null;
    if (receiver != null) reactAppContext.unregisterReceiver(receiver);
    LyricView retired = lyricView;
    lyricView = null;
    if (retired != null) retired.dispose();
  }

  // 没在运行，或仍需向 Dart 发文本事件时，熄屏不暂停。
  private boolean isDisableAutoPause() {
    return !isRunPlayer || isSendLyricTextEvent;
  }
  private void handleScreenOff() {
    isScreenOff = true;
    if (isDisableAutoPause()) return;
    setTempPause(true);
  }

  private void handleScreenOn() {
    isScreenOff = false;
    if (isDisableAutoPause()) return;
    if (lyricView == null) lyricView = new LyricView(host, lyricEvent);
    lyricView.runOnUiThread(() -> {
      synchronized (Lyric.this) {
        if (disposed) return;
        handleGetCurrentLyric(lastLine);
        setTempPause(false);
      }
    });
  }

  private void pausePlayer() {
    if (!isRunPlayer || isShowLyricView || isSendLyricTextEvent) return;
    isRunPlayer = false;
    this.pause();
  }

  private void setCurrentLyric(String lyric, ArrayList<String> extendedLyrics) {
    if (isShowLyricView && !isScreenOff && lyricView != null) {
      lyricView.setLyric(lyric, extendedLyrics);
    }
    if (isSendLyricTextEvent) {
      Map<String, Object> params = new HashMap<>();
      params.put("text", lyric);
      params.put("extendedLyrics", new ArrayList<>(extendedLyrics));
      lyricEvent.sendEvent(lyricEvent.LYRIC_Line_PLAY, params);
    }
  }
  private void handleGetCurrentLyric(int lineNum) {
    lastLine = lineNum;
    if (lineNum >= 0 && lineNum < lines.size()) {
      HashMap line = (HashMap) lines.get(lineNum);
      if (line != null) {
        setCurrentLyric((String) line.get("text"), (ArrayList<String>) line.get("extendedLyrics"));
        return;
      }
    }
    setCurrentLyric("", new ArrayList<>(0));
  }

  public void setSendLyricTextEvent(boolean isSend) {
    if (isSendLyricTextEvent == isSend) return;
    isSendLyricTextEvent = isSend;
    if (isSend) {
      isRunPlayer = true;
    } else {
      pausePlayer();
    }
  }

  /** 显示悬浮歌词窗；成功返回 null，失败返回异常（不抛出）。 */
  public Exception showDesktopLyric(Map<String, Object> options) {
    if (isShowLyricView) return null;
    isShowLyricView = true;
    if (lyricView == null) lyricView = new LyricView(host, lyricEvent);
    try {
      lyricView.showLyricView(options);
    } catch (Exception e) {
      Log.e("Lyric", String.valueOf(e.getMessage()));
      return e;
    }
    isRunPlayer = true;
    return null;
  }

  public void hideDesktopLyric() {
    if (!isShowLyricView) return;
    isShowLyricView = false;
    pausePlayer();
    if (lyricView != null) {
      lyricView.destroy();
      lyricView = null;
    }
  }

  private void refreshLyric() {
    if (!isRunPlayer) return;
    ArrayList<String> extendedLyrics = new ArrayList<>(2);
    if (isShowTranslation && !"".equals(translationText)) extendedLyrics.add(translationText);
    if (isShowRoma && !"".equals(romaLyricText)) extendedLyrics.add(romaLyricText);
    super.setLyric(lyricText, extendedLyrics);
  }

  public void setLyric(String lyric, String translation, String romaLyric) {
    lyricText = lyric;
    translationText = translation;
    romaLyricText = romaLyric;
    refreshLyric();
  }

  @Override
  // 新歌词载入后先清空当前行，等 onPlay 给出行号。
  public void onSetLyric(List lines) {
    this.lines = lines;
    handleGetCurrentLyric(-1);
  }

  @Override
  public void onPlay(int lineNum) {
    handleGetCurrentLyric(lineNum);
  }

  public void pauseLyric() {
    pause();
    if (!isRunPlayer) return;
    handleGetCurrentLyric(-1);
  }

  public void lockLyric() {
    if (lyricView == null) return;
    lyricView.lockView();
  }

  public void unlockLyric() {
    if (lyricView == null) return;
    lyricView.unlockView();
  }

  public void setMaxLineNum(int maxLineNum) {
    if (lyricView == null) return;
    lyricView.setMaxLineNum(maxLineNum);
  }

  public void setWidth(int width) {
    if (lyricView == null) return;
    lyricView.setWidth(width);
  }

  public void setSingleLine(boolean singleLine) {
    if (lyricView == null) return;
    lyricView.setSingleLine(singleLine);
  }

  public void setShowToggleAnima(boolean showToggleAnima) {
    if (lyricView == null) return;
    lyricView.setShowToggleAnima(showToggleAnima);
  }

  public void toggleTranslation(boolean isShowTranslation) {
    this.isShowTranslation = isShowTranslation;
    refreshLyric();
  }

  public void toggleRoma(boolean isShowRoma) {
    this.isShowRoma = isShowRoma;
    refreshLyric();
  }

  public void setPlayedColor(String unplayColor, String playedColor, String shadowColor) {
    if (lyricView == null) return;
    lyricView.setColor(unplayColor, playedColor, shadowColor);
  }

  public void setAlpha(float alpha) {
    if (lyricView == null) return;
    lyricView.setAlpha(alpha);
  }

  public void setTextSize(float size) {
    if (lyricView == null) return;
    lyricView.setTextSize(size);
  }

  public void setLyricTextPosition(String positionX, String positionY) {
    if (lyricView == null) return;
    lyricView.setLyricTextPosition(positionX, positionY);
  }
}
