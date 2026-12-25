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

/// 预加载状态：是否正在加载、上次触发时的进度（秒）、已预取的下一首信息。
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

/// 预先取得下一首的播放地址；地址既未缓存又不可访问时强制刷新一次。距上次触发不足 3 秒时跳过。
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

/// 注册预加载：歌曲剩余不足 10 秒（且总长超过 10 秒）时预取下一首地址；切歌时重置，
/// 切换播放模式时作废已预取的结果（随机模式还会重新抽下一首）。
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
