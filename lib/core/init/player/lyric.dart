import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../utils/legacy_undefined.dart';
import '../../../utils/legacy_string.dart' show legacyString;
import '../../../event/app_event.dart';
import '../../../plugins/player/utils.dart' show updateNowPlayingTitles;
import '../../../store/player/state.dart';
import '../../common.dart';
import '../../desktop_lyric.dart';
import '../../lyric.dart' as lyric;
import '../../player/play_info.dart';

Future<void> _updateRemoteLyric([dynamic lrc = legacyUndefined]) async {
  setLastLyric(lrc);
  final mi = playerState.musicInfo;
  final name = legacyProperty(mi, 'name');
  final singer = legacyProperty(mi, 'singer');
  final album = legacyProperty(mi, 'album');
  if (legacyNullish(lrc)) {
    updateNowPlayingTitles({
      if (name is! LegacyUndefined) 'title': name,
      'artist': legacyNullish(singer) ? '' : singer,
      'album': legacyNullish(album) ? '' : album,
    });
  } else {
    updateNowPlayingTitles({
      'title': lrc,
      'artist': '${legacyString(name)}${legacyTruthy(singer) ? ' - ${legacyString(singer)}' : ''}',
      'album': legacyNullish(album) ? '' : album,
    });
  }
}

Future<void> init(Map<String, dynamic> setting) async {
  await lyric.init();
  await Future.wait([
    lyric.setPlaybackRate(legacyProperty(setting, 'player.playbackRate')),
    lyric.toggleTranslation(
      legacyProperty(setting, 'player.isShowLyricTranslation'),
    ),
    lyric.toggleRoma(legacyProperty(setting, 'player.isShowLyricRoma')),
  ], eagerError: true);

  if (legacyTruthy(setting['desktopLyric.enable'])) {
    showDesktopLyric().catchError((_) {
      updateSetting({'desktopLyric.enable': false});
    });
  }
  if (legacyTruthy(setting['player.isShowBluetoothLyric'])) {
    showRemoteLyric(true).catchError((_) {
      updateSetting({'player.isShowBluetoothLyric': false});
    });
  }
  onDesktopLyricPositionChange((dynamic position) {
    updateSetting({
      'desktopLyric.position.x': legacyProperty(position, 'x'),
      'desktopLyric.position.y': legacyProperty(position, 'y'),
    });
  });
  onLyricLinePlay((dynamic lineInfo) {
    final text = legacyProperty(lineInfo, 'text');
    if (!legacyTruthy(text) && !playerState.isPlay) {
      _updateRemoteLyric();
    } else {
      _updateRemoteLyric(text);
    }
  });

  appEvent.on('play', lyric.play);
  appEvent.on('pause', lyric.pause);
  appEvent.on('stop', lyric.stop);
  appEvent.on('error', lyric.pause);
  appEvent.on('musicToggled', lyric.stop);
  appEvent.on('lyricUpdated', lyric.setLyric);
}
