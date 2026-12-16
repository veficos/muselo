import '../config/legacy_values.dart' show legacyTruthy;
import '../utils/legacy_undefined.dart';
import 'dart:async';

import '../plugins/lyric.dart' as lrc;
import '../plugins/player/utils.dart' show getPosition, updateNowPlayingTitles;
import '../store/player/state.dart';
import '../store/setting/state.dart';
import 'desktop_lyric.dart';

/// init lyric
Future<void> init() => lrc.init();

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

/// play lyric，[time] 单位 ms
void handlePlay(num time) {
  lrc.play(time);
  playDesktopLyric(time).catchError((_) {});
}

/// pause lyric
void pause() {
  lrc.pause();
  pauseDesktopLyric().catchError((_) {});
}

/// stop lyric
void stop() {
  _handleSetLyric('').ignore();
}

/// set playback rate
Future<void> setPlaybackRate(dynamic playbackRate) async {
  lrc.setPlaybackRate(playbackRate);
  await setDesktopLyricPlaybackRate(playbackRate);
  if (playerState.isPlay) {
    Timer.run(() {
      getPosition().then((position) => handlePlay(position * 1000)).ignore();
    });
  }
}

/// toggle show translation
Future<void> toggleTranslation(dynamic isShowTranslation) async {
  lrc.toggleTranslation(isShowTranslation);
  await toggleDesktopLyricTranslation(isShowTranslation);
  if (playerState.isPlay) play();
}

/// toggle show roma lyric
Future<void> toggleRoma(dynamic isShowLyricRoma) async {
  lrc.toggleRoma(isShowLyricRoma);
  await toggleDesktopLyricRoma(isShowLyricRoma);
  if (playerState.isPlay) play();
}

void play() {
  getPosition().then((position) => handlePlay(position * 1000)).ignore();
}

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
