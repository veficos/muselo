import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../event/app_event.dart';
import '../../../event/state_event.dart';
import '../../../plugins/player/play_list.dart' show mediaRequestHeaders;
import '../../../plugins/player/song_prefetcher.dart' show PrefetchItem;
import '../../../plugins/player/track_player.dart' show trackPlayer;
import '../../../store/player/state.dart';
import '../../../store/setting/state.dart';
import '../../../utils/legacy_string.dart' show legacyJsonEqual, legacyJsonNumber;
import '../../../utils/legacy_undefined.dart';
import '../../music/index.dart';
import '../../player/player.dart';

/// 预缓冲的设置项：开启时在后台提前下载接下来的两首（需开启歌曲缓存）。
const preBufferSettingKey = 'player.preBuffer';

/// 当前歌曲播放多久后即使还没下完也开始预缓冲（秒）。直连播放、网速慢时不至于一直等。
const _startAfterSeconds = 20;

/// 本首歌是否已经安排过预缓冲。
var _scheduled = false;

/// 每次切歌或需要重算时加一；异步取地址期间若已变化，丢弃这次结果。
var _generation = 0;

bool get _enabled => settingState.setting[preBufferSettingKey] != false;

/// 让下一次进度更新重新计算要预缓冲的歌。
void _invalidate() {
  _scheduled = false;
  _generation++;
}

/// 取得接下来两首的播放地址，交给播放器在后台按顺序下载进歌曲缓存。
/// 本地歌曲、已下载的歌和正在播放的这首跳过；取地址失败的跳过。
Future<void> _prefetchUpcoming() async {
  final gen = _generation;
  final upcoming = await getUpcomingPlayMusicInfos(2);
  final currentId = legacyProperty(playerState.musicInfo, 'id');
  final items = <PrefetchItem>[];
  final seen = <String>{};
  for (final next in upcoming) {
    final musicInfo = next['musicInfo'];
    if (musicInfo is! Map<String, dynamic>) continue;
    final id = musicInfo['id'];
    if (legacyJsonEqual(id, currentId) || !seen.add('$id')) continue;
    if (musicInfo['source'] == 'local') continue;
    final url = await getMusicUrl(musicInfo: musicInfo).catchError((_) => '');
    if (gen != _generation) return;
    if (url is! String || !url.startsWith('http')) continue;
    items.add((url: url, headers: mediaRequestHeaders(musicInfo['source'])));
  }
  if (gen != _generation || !_enabled) return;
  trackPlayer.prefetchSongs(items);
}

/// 注册预缓冲：每首歌在自己的数据全部到本机（或已播放 [_startAfterSeconds] 秒）后，预缓冲接下来的两首。
/// 切歌、切换播放模式、稍后播放或当前列表变化时重新计算；关闭设置项时取消进行中的预缓冲。
void init() {
  void handleMusicToggled([dynamic _]) => _invalidate();

  void handleConfigUpdated(List<String> keys, Map<String, dynamic> settings) {
    if (keys.contains(preBufferSettingKey) && !_enabled) {
      _invalidate();
      trackPlayer.prefetchSongs(const []);
      return;
    }
    if (keys.contains('player.togglePlayMethod') || keys.contains(preBufferSettingKey)) _invalidate();
  }

  void handleTempPlayListChanged([dynamic _]) => _invalidate();

  void handleListMusicUpdate(List<dynamic> ids) {
    if (ids.any((id) => legacyJsonEqual(id, playerState.playerListId))) _invalidate();
  }

  void handlePlayProgressChanged(dynamic progress) {
    if (_scheduled || !_enabled) return;
    if (!legacyTruthy(legacyProperty(playerState.musicInfo, 'id'))) return;
    final now = legacyJsonNumber(legacyProperty(progress, 'nowPlayTime'));
    if (!trackPlayer.currentSourceLoaded && now < _startAfterSeconds) return;
    _scheduled = true;
    _prefetchUpcoming();
  }

  appEvent.on('musicToggled', handleMusicToggled);
  appEvent.on('myListMusicUpdate', handleListMusicUpdate);
  stateEvent.on('configUpdated', handleConfigUpdated);
  stateEvent.on('playTempPlayListChanged', handleTempPlayListChanged);
  stateEvent.on('playProgressChanged', handlePlayProgressChanged);
}
