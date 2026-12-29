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

// 播放控制核心：切歌（上一首/下一首/列表播放）、取播放地址与重试、加载封面与歌词、收藏/不喜欢等。

/// 打印并写入错误日志（发布版和 iOS 上靠日志排查播放问题）。
void _log(Object? msg) {
  // ignore: avoid_print
  print(msg);
  log.warn('[播放] ${msg != null && (msg is Error || msg is Exception) ? errMessage(msg) : msg}');
}

/// 一个「延迟后自动下一首」的定时器（后台也会触发）；定时退出已生效时不切歌。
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

// 出错后 5 秒切下一首
final _delayNext = _DelayNextTimeout(5000);
// 取链整体超时 100 秒后切下一首
final _loadTimeout = _DelayNextTimeout(100000);

/// 当前播放项里的歌曲信息（可能是下载列表项），没有时为 null。
Map<String, dynamic>? get _curPlayMusic {
  final musicInfo = playerState.playMusicInfo['musicInfo'];
  return legacyNullish(musicInfo) ? null : musicInfo as Map<String, dynamic>;
}

/// 歌曲的 meta；下载列表项取其中保存的原始歌曲的 meta。
dynamic _playMusicMeta(Map<String, dynamic> musicInfo) {
  final info = musicInfo.containsKey('progress')
      ? legacyProperty(legacyProperty(musicInfo, 'metadata'), 'musicInfo')
      : musicInfo;
  return legacyProperty(info, 'meta');
}

/// 取链标识：`歌曲id_换源后歌曲id`，用于判断取链结果是否仍属于当前歌曲。
String _createGettingUrlId(Map<String, dynamic> musicInfo) {
  final toggle = legacyProperty(_playMusicMeta(musicInfo), 'toggleMusicInfo');
  final toggleId = legacyNullish(toggle)
      ? legacyUndefined
      : legacyProperty(toggle, 'id');
  return '${legacyString(legacyProperty(musicInfo, 'id'))}_${legacyNullish(toggleId) ? '' : legacyString(toggleId)}';
}

/// 这次取链的结果是否已作废：取链标识变了、当前歌曲换了，或已经在播放。
///
/// 歌曲 id 按 JS 宽松相等比较（legacyJsonEqual）。
bool _diffCurrentMusicInfo(Map<String, dynamic> curMusicInfo) {
  final current = _curPlayMusic;
  return _createGettingUrlId(curMusicInfo) != muselo.gettingUrlId ||
      !legacyJsonEqual(
        legacyProperty(curMusicInfo, 'id'),
        current == null ? legacyUndefined : legacyProperty(current, 'id'),
      ) ||
      playerState.isPlay;
}

/// 取消正在等待的延迟重试（并让其以 null 结束）。
void Function()? _cancelDelayRetry;

/// 随机等待 2~6 秒后重新取链，用于应对「请求过于频繁」。
Future<dynamic> _delayRetry(
  Map<String, dynamic> musicInfo, [
  bool isRefresh = false,
]) {
  final completer = Completer<dynamic>();
  final time = getRandom(2, 6);
  // 从取链到真正开始播放统一显示「缓冲中」，不再逐步报告取链、重试、换源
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

/// 相当于 JS 的 `promise.then(onValue, onError)`：回调的返回值（可以是 Future）成为新 future 的结果，
/// 回调抛出的异常转为错误。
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

/// 取播放地址，结果为 null 表示已作废（切歌、定时停止或请求被取消）。
///
/// 有换源记录（toggleMusicInfo）时先不换源地取它的地址，失败再按原歌曲取（允许换源）；
/// 请求过于频繁时延迟重试，其它错误自动重试一次，仍失败则抛出。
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

/// 确保是 `Map<String, dynamic>`，必要时复制。
Map<String, dynamic> asMapDyn(Map m) =>
    m is Map<String, dynamic> ? m : Map<String, dynamic>.from(m);

/// 为 [musicInfo] 取播放地址并交给播放器，从 [playerState.nowPlayTime] 处开始。
///
/// 取链失败时显示错误并在 5 秒后切下一首。正在为同一首取链时忽略重复调用。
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
    // 链接已到手：先清掉取链标识（播放状态闸门），新歌的 playing / buffering 才能更新界面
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

/// 异步加载封面与歌词并写入播放器状态；结果回来时歌曲已切换则丢弃。
///
/// [capturedPlayMusicInfo] 用于在恢复播放时固定比较对象。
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
        // 取到了但没有歌词内容：与获取失败一样提示「此歌没有歌词」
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

/// 恢复上次播放的状态：恢复进度（按设置决定是否从上次位置继续）、通知栏信息、封面歌词，不取链。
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

// 连续切歌时 200 毫秒防抖，只为最后一首取链
final _debouncePlay = debounceBackgroundTimer((args) {
  final musicInfo = args![0] as Map<String, dynamic>;
  setMusicUrl(musicInfo);
  _loadPicAndLyric(
    musicInfo,
    legacyProperty(playerState.playMusicInfo, 'listId'),
  );
}, 200);

/// 开始播放当前播放项：必要时先初始化播放器；处于恢复状态时只恢复不取链；否则停止当前播放后取链。
Future<void> _handlePlay() async {
  if (!player.isInitialized()) {
    await checkNotificationPermission();
    checkIgnoringBatteryOptimization();
    final cacheSize = settingState.setting['player.cacheSize'];
    // 'unlimited' 表示不限制缓存大小（只在手动清理时删除）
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
  _advanceRandomUpcoming();

  final restorePlayInfo = muselo.restorePlayInfo;
  if (restorePlayInfo != null) {
    unawaited(_handleRestorePlay(restorePlayInfo));
    muselo.restorePlayInfo = null;
    return;
  }

  final playMusicInfo = playerState.playMusicInfo;
  final musicInfo = playMusicInfo['musicInfo'];
  if (!legacyTruthy(musicInfo)) return;

  // 先记入已播放再等待停止：等待期间若又触发下一首（如加载失败自动切歌与手动切歌同时发生），
  // 已播放列表里能找到当前歌曲，不会误跳回列表开头而重复播放
  _recordPlayed(playMusicInfo);

  await player.setStop();
  appEvent.pause();

  _delayNext.clearDelayNextTimeout();
  _loadTimeout.clearDelayNextTimeout();

  _debouncePlay([musicInfo]);
}

/// 播放列表 [listId] 中 id 为 [id] 的歌曲，找不到时什么也不做。
///
/// 换了列表或开启「自动清空已播放列表」时清空已播放列表；同时清空稍后播放。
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

/// 播放列表 [listId] 中第 [index] 首，其余行为同 [playListById]。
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

/// 没有可播放的歌曲：停止并清空播放项。
Future<void> _handleToggleStop() async {
  await stop();
  Timer.run(() => setPlayMusicInfo(null, null));
}

/// 随机类模式下预先选定的接下来几首（按播放顺序），保证预加载、预缓冲的与实际播放的是同一首。
final List<Map<String, dynamic>> _randomUpcoming = [];

/// 预先选定的随机下一首。
Map<String, dynamic>? get _randomNextMusicInfo => _randomUpcoming.isEmpty ? null : _randomUpcoming.first;

/// 开始播放一首歌时调用：正是预选的第一首就把它移出（后面预选的顺延）；播的是稍后播放的歌时保持不变；
/// 其他情况（手动点歌、回溯、换列表）作废全部预选。
void _advanceRandomUpcoming() {
  if (_randomUpcoming.isEmpty) return;
  final playing = playerState.playMusicInfo;
  if (legacyTruthy(legacyProperty(playing, 'isTempPlay'))) return;
  final first = _randomUpcoming.first;
  if (legacyJsonEqual(legacyProperty(first, 'listId'), legacyProperty(playing, 'listId')) &&
      legacyJsonEqual(legacyProperty(first['musicInfo'], 'id'), legacyProperty(playing['musicInfo'], 'id'))) {
    _randomUpcoming.removeAt(0);
  } else {
    _randomUpcoming.clear();
  }
}

/// 随机类模式下记录已播放：已播放列表用于上一首/下一首回溯；假随机还会按列表记入本轮已播放。临时播放不记录。
void _recordPlayed(Map<String, dynamic> playMusicInfo) {
  final mode = settingState.setting['player.togglePlayMethod'];
  if (!isRandomToggleMode(mode) || legacyTruthy(legacyProperty(playMusicInfo, 'isTempPlay'))) return;
  addPlayedList(playMusicInfo);
  if (mode == MusicToggleMode.shuffle) {
    unawaited(ShuffleRounds.instance.markPlayed(legacyProperty(playMusicInfo, 'listId'), legacyProperty(playMusicInfo['musicInfo'], 'id')));
  }
}

/// 假随机挑下一首：只从当前列表本轮没播过的歌曲中选。
Future<int> _pickShuffle(dynamic listId, List<Map<String, dynamic>> list) =>
    ShuffleRounds.instance.pick(listId, list, currentId: legacyProperty(playerState.playMusicInfo['musicInfo'], 'id'));

/// 作废预先选定的随机下一首。
void resetRandomNextMusicInfo() => _randomUpcoming.clear();

/// 在已播放列表中找当前歌曲的下一首（或上一首）的下标，顺带移除已从原列表删除的歌曲。
///
/// 返回值越界（>= 长度或 < 0）表示已播放列表里没有可回溯的歌曲。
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

/// 列表中当前播放位置的歌曲。
Map<String, dynamic>? _playerMusicInfoIn(List<Map<String, dynamic>> list) {
  final i = playerState.playerPlayIndex;
  return i >= 0 && i < list.length ? list[i] : null;
}

/// 预测自动播放时的下一首（供预加载），不切歌。
///
/// 依次考虑稍后播放、已播放列表回溯、预选的随机下一首，最后按播放模式计算；列表顺序播完或无可播时返回 null。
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
  if (isRandomToggleMode(togglePlayMethod)) {
    _randomUpcoming
      ..clear()
      ..add(nextPlayMusicInfo);
  }
  return nextPlayMusicInfo;
}

/// 预测接下来自动播放的 [count] 首（供预缓冲），不切歌。
///
/// 顺序同 [playNext]：先是稍后播放，再是已播放列表的回溯，之后按播放模式往后数；随机类模式会预先选定并记住，
/// 实际切歌时按记住的顺序播放。列表顺序播完、单曲循环、不切换或回溯中时可能不足 [count] 首。
Future<List<Map<String, dynamic>>> getUpcomingPlayMusicInfos([int count = 2]) async {
  final out = <Map<String, dynamic>>[...playerState.tempPlayList.take(count)];
  if (out.length >= count || _curPlayMusic == null) return out;
  final currentListId = playerState.playerListId;
  if (!legacyTruthy(currentListId)) return out;
  final currentList = getList(currentListId);

  final playedList = playerState.playedList;
  if (playedList.isNotEmpty) {
    var index = _findPlayedIndex(currentList, currentListId, true);
    if (index < playedList.length) {
      // 回溯完之后接哪首要到时候才知道，只给出回溯中的歌。
      while (index < playedList.length && out.length < count) {
        out.add(playedList[index++]);
      }
      return out;
    }
  }

  final need = count - out.length;
  final togglePlayMethod = settingState.setting['player.togglePlayMethod'];
  final r = await filterList(
    listId: currentListId,
    list: currentList,
    playedList: playedList,
    playerMusicInfo: _playerMusicInfoIn(currentList),
    isNext: true,
  );
  final filteredList = r.filteredList;
  if (filteredList.isEmpty) return out;

  if (isRandomToggleMode(togglePlayMethod)) {
    while (_randomUpcoming.length < need) {
      final taken = {for (final m in _randomUpcoming) '${legacyProperty(m['musicInfo'], 'id')}'};
      final candidates = [for (final m in filteredList) if (!taken.contains('${legacyProperty(m, 'id')}')) m];
      if (candidates.isEmpty) break;
      final i = togglePlayMethod == MusicToggleMode.shuffle ? await _pickShuffle(currentListId, candidates) : getRandom(0, candidates.length);
      if (i < 0 || i >= candidates.length) break;
      _randomUpcoming.add({'musicInfo': candidates[i], 'listId': currentListId, 'isTempPlay': false});
    }
    out.addAll(_randomUpcoming.take(need));
    return out;
  }

  var playerIndex = r.playerIndex;
  if (playerIndex == -1) playerIndex = 0;
  for (var k = 1; k <= need; k++) {
    final idx = switch (togglePlayMethod) {
      'listLoop' => (playerIndex + k) % filteredList.length,
      'list' => playerIndex + k < filteredList.length ? playerIndex + k : -1,
      _ => -1,
    };
    if (idx < 0) break;
    out.add({'musicInfo': filteredList[idx], 'listId': currentListId, 'isTempPlay': false});
  }
  return out;
}

/// 切到指定播放项并开始播放。
Future<void> _handlePlayNext(Map<String, dynamic> playMusicInfo) async {
  setPlayMusicInfo(
    legacyProperty(playMusicInfo, 'listId'),
    playMusicInfo['musicInfo'] as Map<String, dynamic>?,
    legacyProperty(playMusicInfo, 'isTempPlay'),
  );
  await _handlePlay();
}

/// 播放下一首。
///
/// 优先取稍后播放，其次已播放列表回溯、预选的随机下一首，最后按播放模式计算。
/// [isAutoToggle] 为 false（用户手动切歌）时，顺序播放、单曲循环、不切换都按列表循环处理。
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

/// 播放上一首。优先回溯已播放列表，否则按播放模式计算；手动切歌时的模式处理同 [playNext]。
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

/// 继续播放；播放器还没有资源时先取链（已在取链中则忽略）。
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

/// 暂停播放。
Future<void> pause() async {
  await player.setPause();
}

/// 停止播放，并在下一轮事件循环发出 stop 事件。
Future<void> stop() async {
  await player.setStop();
  Timer.run(() => appEvent.stop());
}

/// 切换播放/暂停；同时解除定时退出的「播完再停」状态。
void togglePlay() {
  if (muselo.isPlayedStop) muselo.isPlayedStop = false;
  if (playerState.isPlay) {
    pause();
  } else {
    play();
  }
}

/// 把当前播放的歌曲加入「我的收藏」。
void collectMusic() {
  final m = _curPlayMusic;
  if (m == null) return;
  addListMusics(ListIds.love, [
    toMusicInfo(m),
  ], settingState.setting['list.addMusicLocationType']);
}

/// 把当前播放的歌曲移出「我的收藏」。
void uncollectMusic() {
  final m = _curPlayMusic;
  if (m == null) return;
  removeListMusics(ListIds.love, [legacyProperty(toMusicInfo(m), 'id')]);
}

/// 把当前歌曲加入不喜欢列表（按歌名+歌手）并切到下一首。
Future<void> dislikeMusic() async {
  final m = _curPlayMusic;
  if (m == null) return;
  final minfo = toMusicInfo(m);
  await addDislikeInfo([
    {'name': minfo['name'], 'singer': minfo['singer']},
  ]);
  await playNext(true);
}
