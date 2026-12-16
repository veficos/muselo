import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../event/app_event.dart';
import '../../../event/state_event.dart';
import '../../../plugins/player/utils.dart' show isCached;
import '../../../store/player/state.dart';
import '../../../utils/legacy_string.dart' show legacyJsonNumber;
import '../../../utils/legacy_undefined.dart';
import '../../../utils/request.dart' show checkUrl;
import '../../music/index.dart';
import '../../player/player.dart';

class _PreloadMusicInfo {
  bool isLoading = false;
  dynamic preProgress = 0;
  Map<String, dynamic>? info;
}

final _preloadMusicInfo = _PreloadMusicInfo();

void _resetPreloadInfo() {
  _preloadMusicInfo.preProgress = 0;
  _preloadMusicInfo.info = null;
  _preloadMusicInfo.isLoading = false;
}

Future<void> _preloadNextMusicUrl(dynamic curTime) async {
  if (_preloadMusicInfo.isLoading ||
      legacyJsonNumber(curTime) -
              legacyJsonNumber(_preloadMusicInfo.preProgress) <
          3) {
    return;
  }
  _preloadMusicInfo.isLoading = true;
  // ignore: avoid_print
  print('preload next music url');
  final info = await getNextPlayMusicInfo();
  if (info != null) {
    _preloadMusicInfo.info = info;
    final musicInfo = info['musicInfo'] as Map<String, dynamic>;
    final url = await getMusicUrl(musicInfo: musicInfo).catchError((_) => '');
    if (legacyTruthy(url)) {
      // ignore: avoid_print
      print('preload url $url');
      final results = await Future.wait<bool>([
        isCached(url),
        checkUrl(url).then((_) => true).catchError((_) => false),
      ], eagerError: true);
      if (!results[0] && !results[1]) {
        final refreshedUrl = await getMusicUrl(
          musicInfo: musicInfo,
          isRefresh: true,
        ).catchError((_) => '');
        // ignore: avoid_print
        print('preload url refresh $refreshedUrl');
      }
    }
  }
  _preloadMusicInfo.isLoading = false;
}

void init() {
  void setProgress(dynamic time, [dynamic _]) {
    if (!legacyTruthy(legacyProperty(playerState.musicInfo, 'id'))) return;
    _preloadMusicInfo.preProgress = time;
  }

  void handleSetPlayInfo() {
    _resetPreloadInfo();
  }

  void handleConfigUpdated(List<String> keys, Map<String, dynamic> settings) {
    if (!keys.contains('player.togglePlayMethod')) return;
    final info = _preloadMusicInfo.info;
    if (info == null || legacyTruthy(legacyProperty(info, 'isTempPlay'))) {
      return;
    }
    resetRandomNextMusicInfo();
    _preloadMusicInfo.info = null;
    _preloadMusicInfo.preProgress = legacyProperty(
      playerState.progress,
      'nowPlayTime',
    );
  }

  void handlePlayProgressChanged(dynamic progress) {
    final duration = legacyProperty(progress, 'maxPlayTime');
    final now = legacyProperty(progress, 'nowPlayTime');
    if (legacyJsonNumber(duration) > 10 &&
        legacyJsonNumber(duration) - legacyJsonNumber(now) < 10 &&
        _preloadMusicInfo.info == null) {
      _preloadNextMusicUrl(now);
    }
  }

  appEvent.on('setProgress', setProgress);
  appEvent.on('musicToggled', handleSetPlayInfo);
  stateEvent.on('configUpdated', handleConfigUpdated);
  stateEvent.on('playProgressChanged', handlePlayProgressChanged);
}
