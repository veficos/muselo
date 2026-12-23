package com.muselo.app.lyric;

import java.util.HashMap;
import java.util.Map;

public class LyricEvent {
  final String SET_VIEW_POSITION = "set-position";
  final String LYRIC_Line_PLAY = "lyric-line-play";

  private final LyricModule module;
  LyricEvent(LyricModule module) { this.module = module; }

  /** Lyric events carry their data under "payload" so a field named "name" survives. */
  public void sendEvent(String eventName, Map<String, Object> params) {
    Map<String, Object> event = new HashMap<>();
    event.put("payload", params);
    module.emit(eventName, event);
  }
}
