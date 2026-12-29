package com.muselo.app.lyric;

import java.util.HashMap;
import java.util.Map;

/** 歌词相关事件的发送器，经 lyricDesktop 通道的事件流发给 Dart。 */
public class LyricEvent {
  final String SET_VIEW_POSITION = "set-position";
  final String LYRIC_Line_PLAY = "lyric-line-play";

  private final LyricModule module;
  LyricEvent(LyricModule module) { this.module = module; }

  /** 事件数据统一放在 "payload" 下，避免与事件自带的 "name" 字段冲突被覆盖。 */
  public void sendEvent(String eventName, Map<String, Object> params) {
    Map<String, Object> event = new HashMap<>();
    event.put("payload", params);
    module.emit(eventName, event);
  }
}
