import '../config/legacy_values.dart' show legacyTruthy;
import '../utils/legacy_undefined.dart';
import 'dart:async';

import '../plugins/lyric.dart' as lrc;
import '../plugins/player/utils.dart' show getPosition, updateNowPlayingTitles;
import '../store/player/state.dart';
import '../store/setting/state.dart';
import 'desktop_lyric.dart';

// 歌词播放的业务层：同时驱动应用内歌词、桌面歌词，并按设置把整首歌词推给系统媒体信息。

/// 初始化歌词播放器。
Future<void> init() => lrc.init();

/// 设置歌词到应用内与桌面歌词；开启「蓝牙显示完整歌词」时同时推送给系统媒体信息。
Future<void> _handleSetLyric(
  dynamic lyric, [
  dynamic translation = '',
  dynamic romalrc = '',
]) async {
  lrc.setLyric(lyric, translation, romalrc);
  await setDesktopLyric(lyric, translation, romalrc);
  if (legacyTruthy(settingState.setting['player.isShowBluetoothFullLyric'])) {
    updateNowPlayingTitles({'lyric': lyric}).ignore();
  }
}

/// 从 [time]（毫秒）处开始播放歌词。
void handlePlay(num time) {
  lrc.play(time);
  playDesktopLyric(time).catchError((_) {});
}

/// 暂停歌词滚动。
void pause() {
  lrc.pause();
  pauseDesktopLyric().catchError((_) {});
}

/// 停止并清空歌词。
void stop() {
  _handleSetLyric('').ignore();
}

/// 设置歌词播放速率，正在播放时按当前进度重新同步。
Future<void> setPlaybackRate(dynamic playbackRate) async {
  lrc.setPlaybackRate(playbackRate);
  await setDesktopLyricPlaybackRate(playbackRate);
  if (playerState.isPlay) {
    Timer.run(() {
      getPosition().then((position) => handlePlay(position * 1000)).ignore();
    });
  }
}

/// 切换是否显示翻译歌词，正在播放时重新同步进度。
Future<void> toggleTranslation(dynamic isShowTranslation) async {
  lrc.toggleTranslation(isShowTranslation);
  await toggleDesktopLyricTranslation(isShowTranslation);
  if (playerState.isPlay) play();
}

/// 切换是否显示罗马音歌词，正在播放时重新同步进度。
Future<void> toggleRoma(dynamic isShowLyricRoma) async {
  lrc.toggleRoma(isShowLyricRoma);
  await toggleDesktopLyricRoma(isShowLyricRoma);
  if (playerState.isPlay) play();
}

/// 按播放器当前位置继续播放歌词。
void play() {
  getPosition().then((position) => handlePlay(position * 1000)).ignore();
}

/// 把当前歌曲的歌词（含翻译、罗马音）设置到各歌词视图；没有歌词时不覆盖，正在播放时同步进度。
Future<void> setLyric() async {
  final info = playerState.musicInfo;
  if (!legacyTruthy(legacyProperty(info, 'id'))) return;
  final lyric = legacyProperty(info, 'lrc');
  if (legacyTruthy(lyric)) {
    final translation = legacyProperty(info, 'tlrc');
    final roma = legacyProperty(info, 'rlrc');
    await _handleSetLyric(
      lyric,
      legacyTruthy(translation) ? translation : '',
      legacyTruthy(roma) ? roma : '',
    );
  }
  if (playerState.isPlay) play();
}
