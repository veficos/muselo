import '../../utils/native_modules/background_timer.dart';
import '../../config/legacy_values.dart'
    show legacyTruthy, legacyBundleBoolean, legacyParseInt;
import 'dart:async';

import '../../config/constant.dart';
import '../../config/global_data.dart';
import '../../event/app_event.dart';
import '../../event/future_reaction.dart';
import '../../lang/i18n.dart';
import '../../plugins/player/index.dart' as player;
import '../../store/player/state.dart';
import '../../store/setting/state.dart';
import '../../utils/common.dart';
import '../../utils/legacy_string.dart' show legacyString, legacyJsonEqual;
import '../../utils/legacy_undefined.dart';
import '../../utils/legacy_array_property.dart';
import '../../utils/message.dart';
import '../../utils/tools.dart';
import '../../utils/log.dart' show log;
import '../dislike_list.dart';
import '../list.dart';
import '../music/index.dart' as music;
import '../music/utils.dart' show errMessage;
import 'play_info.dart';
import 'play_status.dart';
import 'played_list.dart';
import 'shuffle_rounds.dart';
import 'temp_play_list.dart';
import 'utils.dart';

void _log(Object? msg) {
  // ignore: avoid_print
  print(msg);
  log.warn('[播放] ${msg != null && (msg is Error || msg is Exception) ? errMessage(msg) : msg}');
}

class _DelayNextTimeout {
  final int delay;
  Timer? _timeout;
  _DelayNextTimeout(this.delay);
  void clearDelayNextTimeout() {
    _timeout?.cancel();
    _timeout = null;
  }

  void addDelayNextTimeout() {
    clearDelayNextTimeout();
    _timeout = backgroundTimeout(Duration(milliseconds: delay), () {
      _timeout = null;
      if (muselo.isPlayedStop) return;
      _log('delay next timeout timeout $delay');
      playNext(true);
    });
  }
}

final _delayNext = _DelayNextTimeout(5000);
final _loadTimeout = _DelayNextTimeout(100000);

Map<String, dynamic>? get _curPlayMusic {
  final musicInfo = playerState.playMusicInfo['musicInfo'];
  return legacyNullish(musicInfo) ? null : musicInfo as Map<String, dynamic>;
}

dynamic _playMusicMeta(Map<String, dynamic> musicInfo) {
  final info = musicInfo.containsKey('progress')
      ? legacyProperty(legacyProperty(musicInfo, 'metadata'), 'musicInfo')
      : musicInfo;
  return legacyProperty(info, 'meta');
}

String _createGettingUrlId(Map<String, dynamic> musicInfo) {
  final toggle = legacyProperty(_playMusicMeta(musicInfo), 'toggleMusicInfo');
  final toggleId = legacyNullish(toggle)
      ? legacyUndefined
      : legacyProperty(toggle, 'id');
  return '${legacyString(legacyProperty(musicInfo, 'id'))}_${legacyNullish(toggleId) ? '' : legacyString(toggleId)}';
}

/// 检查音乐信息是否已更改；歌曲 ID 按 JS 宽松相等比较（legacyJsonEqual）。
bool _diffCurrentMusicInfo(Map<String, dynamic> curMusicInfo) {
  final current = _curPlayMusic;
  return _createGettingUrlId(curMusicInfo) != muselo.gettingUrlId ||
      !legacyJsonEqual(
        legacyProperty(curMusicInfo, 'id'),
        current == null ? legacyUndefined : legacyProperty(current, 'id'),
      ) ||
      playerState.isPlay;
}

void Function()? _cancelDelayRetry;

Future<dynamic> _delayRetry(
  Map<String, dynamic> musicInfo, [
  bool isRefresh = false,
]) {
  final completer = Completer<dynamic>();
  final time = getRandom(2, 6);
  // 取链到真正开始播放之间统一显示「缓冲中，请稍等」，不再逐步报告取链、重试、换源
  setStatusText(i18n.t('player__buffering'));
  final timeout = Timer(Duration(seconds: time), () {
    _getMusicPlayUrl(musicInfo, isRefresh, true)
        .then((result) {
          _cancelDelayRetry = null;
          if (!completer.isCompleted) completer.complete(result);
        })
        .catchError((Object err) {
          _cancelDelayRetry = null;
          if (!completer.isCompleted) completer.completeError(err);
        });
  });
  _cancelDelayRetry = () {
    timeout.cancel();
    _cancelDelayRetry = null;
    if (!completer.isCompleted) completer.complete(null);
  };
  return completer.future;
}

Future<dynamic> _musicUrlReaction(
  Future<dynamic> source, {
  FutureOr<dynamic> Function(dynamic)? onValue,
  FutureOr<dynamic> Function(Object, StackTrace)? onError,
}) {
  final completion = Completer<dynamic>();
  source.then<void>((value) {
    try {
      completion.complete(onValue == null ? value : onValue(value));
    } catch (error, stack) {
      completion.completeError(error, stack);
    }
  }, onError: (Object error, StackTrace stack) {
    if (onError == null) {
      completion.completeError(error, stack);
      return;
    }
    try {
      completion.complete(onError(error, stack));
    } catch (error, stack) {
      completion.completeError(error, stack);
    }
  });
  return completion.future;
}

Future<dynamic> _getMusicPlayUrl(
  Map<String, dynamic> musicInfo, [
  bool isRefresh = false,
  bool isRetryed = false,
]) async {
  setStatusText(i18n.t('player__buffering'));
  _loadTimeout.addDelayNextTimeout();

  final toggleMusicInfo = legacyProperty(
    _playMusicMeta(musicInfo),
    'toggleMusicInfo',
  );
  Future<dynamic> request;
  try {
    if (!legacyTruthy(toggleMusicInfo)) throw Exception('not found');
    if (toggleMusicInfo is! Map && toggleMusicInfo is! List) {
      throw ArgumentError('Invalid toggle music');
    }
    final toggle = toggleMusicInfo is Map
        ? asMapDyn(toggleMusicInfo)
        : legacySongCopy(toggleMusicInfo);
    request = music.getMusicUrl(
      musicInfo: toggle,
      isRefresh: isRefresh,
      allowToggleSource: false,
    );
  } catch (error, stack) {
    request = Future<dynamic>.error(error, stack);
  }

  final fallback = _musicUrlReaction(request, onError: (_, _) async {
    return music.getMusicUrl(
      musicInfo: musicInfo,
      isRefresh: isRefresh,
      onToggleSource: ([mInfo]) {
        if (_diffCurrentMusicInfo(musicInfo)) return;
        setStatusText(i18n.t('player__buffering'));
      },
    );
  });
  final checked = _musicUrlReaction(fallback, onValue: (url) {
    if (muselo.isPlayedStop || _diffCurrentMusicInfo(musicInfo)) return null;
    return url;
  });
  return _musicUrlReaction(checked, onError: (err, stack) async {
    final msg = errMessage(err);
    if (muselo.isPlayedStop ||
        _diffCurrentMusicInfo(musicInfo) ||
        msg == RequestMsg.cancelRequest) {
      return null;
    }
    if (msg == RequestMsg.tooManyRequests) {
      return _delayRetry(musicInfo, isRefresh);
    }
    if (!isRetryed) return _getMusicPlayUrl(musicInfo, isRefresh, true);
    Error.throwWithStackTrace(err, stack);
  });
}

Map<String, dynamic> asMapDyn(Map m) =>
    m is Map<String, dynamic> ? m : Map<String, dynamic>.from(m);

void setMusicUrl(Map<String, dynamic> musicInfo, [bool isRefresh = false]) {
  if (!_diffCurrentMusicInfo(musicInfo)) return;
  _cancelDelayRetry?.call();
  muselo.gettingUrlId = _createGettingUrlId(musicInfo);
  final loaded = eventFutureReaction(_getMusicPlayUrl(musicInfo, isRefresh), (
    url,
  ) {
    if (!legacyTruthy(url)) return;
    final link = Uri.tryParse(legacyString(url));
    _log('已取得链接 ${musicInfo['source']} ${musicInfo['name']} -> ${link == null ? '?' : '${link.scheme}://${link.host}${link.path}'}');
    // 链接已到手：先放开播放状态闸门，新曲的 playing / buffering 才能更新界面。
    muselo.gettingUrlId = '';
    _loadTimeout.clearDelayNextTimeout();
    player.setResource(musicInfo, url, playerState.nowPlayTime);
  });
  eventFutureReaction<void>(
    loaded,
    (_) {},
    onError: (err, stack) {
      _log(err);
      setStatusText(errMessage(err));
      appEvent.error();
      _delayNext.addDelayNextTimeout();
    },
  ).whenComplete(() {
    if (identical(musicInfo, _curPlayMusic)) {
      muselo.gettingUrlId = '';
      _loadTimeout.clearDelayNextTimeout();
      player.resyncPlaybackState();
    }
  });
}

void _loadPicAndLyric(
  Map<String, dynamic> musicInfo,
  dynamic listId, {
  Map<String, dynamic>? capturedPlayMusicInfo,
}) {
  dynamic currentId() {
    final info =
        (capturedPlayMusicInfo ?? playerState.playMusicInfo)['musicInfo'];
    return legacyNullish(info) ? legacyUndefined : legacyProperty(info, 'id');
  }

  music.getPicPath(musicInfo: musicInfo, listId: listId).then((url) {
    if (!legacyJsonEqual(legacyProperty(musicInfo, 'id'), currentId()) ||
        legacyJsonEqual(legacyProperty(playerState.musicInfo, 'pic'), url) ||
        legacyJsonEqual(playerState.loadErrorPicUrl, url)) {
      return;
    }
    setMusicInfo({'pic': url});
    appEvent.picUpdated();
  }, onError: (Object _) {
  });

  lyricUnavailable.value = false;
  music
      .getLyricInfo(musicInfo: musicInfo)
      .then((lyricInfo) {
        if (!legacyJsonEqual(legacyProperty(musicInfo, 'id'), currentId())) {
          return;
        }
        setMusicInfo({
          'lrc': lyricInfo['lyric'],
          'tlrc': lyricInfo['tlyric'],
          'muselolrc': lyricInfo['muselolyric'],
          'rlrc': lyricInfo['rlyric'],
          'rawlrc': (lyricInfo['rawlrcInfo'] as Map?)?['lyric'],
        });
        appEvent.lyricUpdated();
        // 取到了但没有歌词内容：与获取失败一样提示「此歌没有歌词」。
        final lyric = lyricInfo['lyric']?.toString().trim() ?? '';
        lyricUnavailable.value = lyric.isEmpty;
        if (lyric.isEmpty) setStatusText(i18n.t('lyric__load_error'));
      })
      .catchError((Object err) {
        _log(err);
        if (!legacyJsonEqual(legacyProperty(musicInfo, 'id'), currentId())) {
          return;
        }
        lyricUnavailable.value = true;
        setStatusText(i18n.t('lyric__load_error'));
      });
}

/// 恢复上次播放的状态
Future<void> _handleRestorePlay(Map<String, dynamic> restorePlayInfo) async {
  final musicInfo = _curPlayMusic;
  if (musicInfo == null) return;

  Timer.run(
    () => appEvent.emit('setProgress', [
      legacyTruthy(settingState.setting['player.isSavePlayTime'])
          ? legacyProperty(restorePlayInfo, 'time')
          : 0,
      legacyProperty(restorePlayInfo, 'maxTime'),
    ]),
  );

  final playMusicInfo = playerState.playMusicInfo;

  unawaited(player.initTrackInfo(musicInfo, playerState.musicInfo));

  _loadPicAndLyric(
    musicInfo,
    legacyProperty(playMusicInfo, 'listId'),
    capturedPlayMusicInfo: playMusicInfo,
  );

  _recordPlayed(playMusicInfo);
}

final _debouncePlay = debounceBackgroundTimer((args) {
  final musicInfo = args![0] as Map<String, dynamic>;
  setMusicUrl(musicInfo);
  _loadPicAndLyric(
    musicInfo,
    legacyProperty(playerState.playMusicInfo, 'listId'),
  );
}, 200);

/// 处理音乐播放
Future<void> _handlePlay() async {
  if (!player.isInitialized()) {
    await checkNotificationPermission();
    checkIgnoringBatteryOptimization();
    final cacheSize = settingState.setting['player.cacheSize'];
    // 'unlimited'：不限制缓存大小（只在手动清理时删除）。
    final num parsedCacheSize = cacheSize == 'unlimited'
        ? double.infinity
        : legacyTruthy(cacheSize)
        ? legacyParseInt(legacyString(cacheSize))
        : 0;
    await player.initial(
      volume: settingState.setting['player.volume'],
      playRate: settingState.setting['player.playbackRate'],
      cacheSize: parsedCacheSize,
      isHandleAudioFocus: legacyBundleBoolean(
        settingState.setting['player.isHandleAudioFocus'],
        true,
      ),
      isEnableAudioOffload: legacyBundleBoolean(
        settingState.setting['player.isEnableAudioOffload'],
        true,
      ),
    );
  }

  if (muselo.isPlayedStop) muselo.isPlayedStop = false;
  resetRandomNextMusicInfo();

  final restorePlayInfo = muselo.restorePlayInfo;
  if (restorePlayInfo != null) {
    unawaited(_handleRestorePlay(restorePlayInfo));
    muselo.restorePlayInfo = null;
    return;
  }

  final playMusicInfo = playerState.playMusicInfo;
  final musicInfo = playMusicInfo['musicInfo'];
  if (!legacyTruthy(musicInfo)) return;

  // 先记入已播放再等待停止：等待期间若又触发下一曲（如加载失败自动切歌与手动切歌同时发生），
  // 已播放列表里找得到当前歌曲，不会误跳回列表开头而重复播放
  _recordPlayed(playMusicInfo);

  await player.setStop();
  appEvent.pause();

  _delayNext.clearDelayNextTimeout();
  _loadTimeout.clearDelayNextTimeout();

  _debouncePlay([musicInfo]);
}

/// 播放列表内歌曲
Future<void> playListById(dynamic listId, String id) async {
  final prevListId = playerState.playerListId;
  setPlayListId(listId);
  final list = getList(listId);
  final idx = list.indexWhere((m) => m['id'] == id);
  if (idx < 0) return;
  setPlayMusicInfo(listId, list[idx]);
  if (legacyTruthy(settingState.setting['player.isAutoCleanPlayedList']) ||
      !legacyJsonEqual(prevListId, listId)) {
    clearPlayedList();
  }
  clearTempPlayeList();
  await _handlePlay();
}

/// 播放列表内歌曲
Future<void> playList(dynamic listId, dynamic index) async {
  final prevListId = playerState.playerListId;
  setPlayListId(listId);
  final list = getList(listId);
  setPlayMusicInfo(listId, legacyArrayProperty(list, index));
  if (legacyTruthy(settingState.setting['player.isAutoCleanPlayedList']) ||
      !legacyJsonEqual(prevListId, listId)) {
    clearPlayedList();
  }
  clearTempPlayeList();
  await _handlePlay();
}

Future<void> _handleToggleStop() async {
  await stop();
  Timer.run(() => setPlayMusicInfo(null, null));
}

Map<String, dynamic>? _randomNextMusicInfo;

/// 随机类模式下记录已播放：已播放列表用于上一曲/下一曲回溯；假随机另按列表记入本轮已播放
void _recordPlayed(Map<String, dynamic> playMusicInfo) {
  final mode = settingState.setting['player.togglePlayMethod'];
  if (!isRandomToggleMode(mode) || legacyTruthy(legacyProperty(playMusicInfo, 'isTempPlay'))) return;
  addPlayedList(playMusicInfo);
  if (mode == MusicToggleMode.shuffle) {
    unawaited(ShuffleRounds.instance.markPlayed(legacyProperty(playMusicInfo, 'listId'), legacyProperty(playMusicInfo['musicInfo'], 'id')));
  }
}

/// 假随机挑下一首：只选当前列表本轮没播过的歌曲
Future<int> _pickShuffle(dynamic listId, List<Map<String, dynamic>> list) =>
    ShuffleRounds.instance.pick(listId, list, currentId: legacyProperty(playerState.playMusicInfo['musicInfo'], 'id'));

void resetRandomNextMusicInfo() {
  if (_randomNextMusicInfo != null) _randomNextMusicInfo = null;
}

/// 从已播放列表中找下一首（或上一首），并移除已从原列表删除的歌曲；返回 index
int _findPlayedIndex(
  List<Map<String, dynamic>> currentList,
  dynamic currentListId,
  bool isNext,
) {
  final playMusicInfo = playerState.playMusicInfo;
  final playedList = playerState.playedList;
  dynamic currentId = legacyUndefined;
  if (legacyTruthy(legacyProperty(playMusicInfo, 'isTempPlay'))) {
    final i = playerState.playerPlayIndex;
    if (i >= 0 && i < currentList.length) {
      currentId = legacyProperty(currentList[i], 'id');
    }
  } else {
    currentId = legacyProperty(playMusicInfo['musicInfo'], 'id');
  }
  var index =
      playedList.indexWhere(
        (m) => legacyProperty(m['musicInfo'], 'id') == currentId,
      ) +
      (isNext ? 1 : -1);
  while (isNext ? index < playedList.length : index > -1) {
    final pmi = playedList[index];
    final id = legacyProperty(pmi['musicInfo'], 'id');
    if (legacyJsonEqual(legacyProperty(pmi, 'listId'), currentListId) &&
        !currentList.any((m) => legacyProperty(m, 'id') == id)) {
      removePlayedList(index);
      index += isNext ? 1 : -1;
      continue;
    }
    break;
  }
  return index;
}

Map<String, dynamic>? _playerMusicInfoIn(List<Map<String, dynamic>> list) {
  final i = playerState.playerPlayIndex;
  return i >= 0 && i < list.length ? list[i] : null;
}

Future<Map<String, dynamic>?> getNextPlayMusicInfo() async {
  if (playerState.tempPlayList.isNotEmpty) return playerState.tempPlayList[0];
  if (_curPlayMusic == null) return null;
  if (_randomNextMusicInfo != null) return _randomNextMusicInfo;

  final currentListId = playerState.playerListId;
  if (!legacyTruthy(currentListId)) return null;
  final currentList = getList(currentListId);

  final playedList = playerState.playedList;
  if (playedList.isNotEmpty) {
    final index = _findPlayedIndex(currentList, currentListId, true);
    if (index < playedList.length) return playedList[index];
  }
  final r = await filterList(
    listId: currentListId,
    list: currentList,
    playedList: playedList,
    playerMusicInfo: _playerMusicInfoIn(currentList),
    isNext: true,
  );
  final filteredList = r.filteredList;
  var playerIndex = r.playerIndex;
  if (filteredList.isEmpty) return null;
  if (playerIndex == -1) playerIndex = 0;
  var nextIndex = playerIndex;

  final togglePlayMethod = settingState.setting['player.togglePlayMethod'];
  switch (togglePlayMethod) {
    case 'listLoop':
      nextIndex = playerIndex == filteredList.length - 1 ? 0 : playerIndex + 1;
      break;
    case 'random':
      nextIndex = getRandom(0, filteredList.length);
      break;
    case 'shuffle':
      nextIndex = await _pickShuffle(currentListId, filteredList);
      break;
    case 'list':
      nextIndex = playerIndex == filteredList.length - 1 ? -1 : playerIndex + 1;
      break;
    case 'singleLoop':
      break;
    default:
      return null;
  }
  if (nextIndex < 0) return null;

  final nextPlayMusicInfo = {
    'musicInfo': filteredList[nextIndex],
    'listId': currentListId,
    'isTempPlay': false,
  };
  if (isRandomToggleMode(togglePlayMethod)) _randomNextMusicInfo = nextPlayMusicInfo;
  return nextPlayMusicInfo;
}

Future<void> _handlePlayNext(Map<String, dynamic> playMusicInfo) async {
  setPlayMusicInfo(
    legacyProperty(playMusicInfo, 'listId'),
    playMusicInfo['musicInfo'] as Map<String, dynamic>?,
    legacyProperty(playMusicInfo, 'isTempPlay'),
  );
  await _handlePlay();
}

/// 下一曲
Future<void> playNext([bool isAutoToggle = false]) async {
  if (playerState.tempPlayList.isNotEmpty) {
    final playMusicInfo = playerState.tempPlayList[0];
    removeTempPlayList(0);
    await _handlePlayNext(playMusicInfo);
    return;
  }

  if (_curPlayMusic == null) return _handleToggleStop();
  final currentListId = playerState.playerListId;
  if (!legacyTruthy(currentListId)) {
    return _handleToggleStop();
  }
  final currentList = getList(currentListId);

  final playedList = playerState.playedList;
  if (playedList.isNotEmpty) {
    final index = _findPlayedIndex(currentList, currentListId, true);
    if (index < playedList.length) {
      await _handlePlayNext(playedList[index]);
      return;
    }
  }
  final randomNext = _randomNextMusicInfo;
  if (randomNext != null) {
    await _handlePlayNext(randomNext);
    return;
  }
  final r = await filterList(
    listId: currentListId,
    list: currentList,
    playedList: playedList,
    playerMusicInfo: _playerMusicInfoIn(currentList),
    isNext: true,
  );
  final filteredList = r.filteredList;
  var playerIndex = r.playerIndex;
  if (filteredList.isEmpty) return _handleToggleStop();
  if (playerIndex == -1) playerIndex = 0;
  var nextIndex = playerIndex;

  var togglePlayMethod = settingState.setting['player.togglePlayMethod'];
  if (!isAutoToggle) {
    switch (togglePlayMethod) {
      case 'list':
      case 'singleLoop':
      case 'none':
        togglePlayMethod = 'listLoop';
    }
  }
  switch (togglePlayMethod) {
    case 'listLoop':
      nextIndex = playerIndex == filteredList.length - 1 ? 0 : playerIndex + 1;
      break;
    case 'random':
      nextIndex = getRandom(0, filteredList.length);
      break;
    case 'shuffle':
      nextIndex = await _pickShuffle(currentListId, filteredList);
      break;
    case 'list':
      nextIndex = playerIndex == filteredList.length - 1 ? -1 : playerIndex + 1;
      break;
    case 'singleLoop':
      break;
    default:
      return;
  }
  if (nextIndex < 0) return;

  await _handlePlayNext({
    'musicInfo': filteredList[nextIndex],
    'listId': currentListId,
    'isTempPlay': false,
  });
}

/// 上一曲
Future<void> playPrev([bool isAutoToggle = false]) async {
  final playMusicInfo = playerState.playMusicInfo;
  if (_curPlayMusic == null) return _handleToggleStop();
  final currentListId = playerState.playerListId;
  if (!legacyTruthy(currentListId)) {
    return _handleToggleStop();
  }
  final currentList = getList(currentListId);

  final playedList = playerState.playedList;
  if (playedList.isNotEmpty) {
    final index = _findPlayedIndex(currentList, currentListId, false);
    if (index > -1) {
      await _handlePlayNext(playedList[index]);
      return;
    }
  }

  final r = await filterList(
    listId: currentListId,
    list: currentList,
    playedList: playedList,
    playerMusicInfo: _playerMusicInfoIn(currentList),
    isNext: false,
  );
  final filteredList = r.filteredList;
  var playerIndex = r.playerIndex;
  if (filteredList.isEmpty) return _handleToggleStop();
  if (playerIndex == -1) playerIndex = 0;
  var nextIndex = playerIndex;
  if (!legacyTruthy(legacyProperty(playMusicInfo, 'isTempPlay'))) {
    var togglePlayMethod = settingState.setting['player.togglePlayMethod'];
    if (!isAutoToggle) {
      switch (togglePlayMethod) {
        case 'list':
        case 'singleLoop':
        case 'none':
          togglePlayMethod = 'listLoop';
      }
    }
    switch (togglePlayMethod) {
      case 'random':
        nextIndex = getRandom(0, filteredList.length);
        break;
      case 'shuffle':
        nextIndex = await _pickShuffle(currentListId, filteredList);
        break;
      case 'listLoop':
      case 'list':
        nextIndex = playerIndex == 0
            ? filteredList.length - 1
            : playerIndex - 1;
        break;
      case 'singleLoop':
        break;
      default:
        return;
    }
    if (nextIndex < 0) return;
  }

  await _handlePlayNext({
    'musicInfo': filteredList[nextIndex],
    'listId': currentListId,
    'isTempPlay': false,
  });
}

/// 恢复播放
void play() {
  final musicInfo = _curPlayMusic;
  if (musicInfo == null) return;
  if (player.isEmpty()) {
    if (_createGettingUrlId(musicInfo) != muselo.gettingUrlId) {
      setMusicUrl(musicInfo);
    }
    return;
  }
  player.setPlay();
}

/// 暂停播放
Future<void> pause() async {
  await player.setPause();
}

/// 停止播放
Future<void> stop() async {
  await player.setStop();
  Timer.run(() => appEvent.stop());
}

/// 播放、暂停播放切换
void togglePlay() {
  if (muselo.isPlayedStop) muselo.isPlayedStop = false;
  if (playerState.isPlay) {
    pause();
  } else {
    play();
  }
}

/// 收藏当前播放的歌曲
void collectMusic() {
  final m = _curPlayMusic;
  if (m == null) return;
  addListMusics(ListIds.love, [
    toMusicInfo(m),
  ], settingState.setting['list.addMusicLocationType']);
}

/// 取消收藏当前播放的歌曲
void uncollectMusic() {
  final m = _curPlayMusic;
  if (m == null) return;
  removeListMusics(ListIds.love, [legacyProperty(toMusicInfo(m), 'id')]);
}

/// 不喜欢当前播放的歌曲
Future<void> dislikeMusic() async {
  final m = _curPlayMusic;
  if (m == null) return;
  final minfo = toMusicInfo(m);
  await addDislikeInfo([
    {'name': minfo['name'], 'singer': minfo['singer']},
  ]);
  await playNext(true);
}
