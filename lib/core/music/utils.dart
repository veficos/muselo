import '../../utils/native_modules/background_timer.dart';
import 'dart:async';

import '../../config/global_data.dart';
import '../../config/legacy_values.dart';
import '../../lang/i18n.dart';
import '../../models/types.dart';
import '../../store/setting/state.dart';
import '../../utils/data.dart' as data;
import '../../utils/index.dart';
import '../../utils/legacy_undefined.dart';
import '../../utils/log.dart' show log;
import '../../utils/legacy_object_property.dart' show legacyIncludes;
import '../../utils/legacy_string.dart' show legacyString;
import '../../utils/message.dart';
import '../../utils/music_sdk/api_source.dart';
import '../../utils/music_sdk/index.dart' as music_sdk;
import '../../utils/tools.dart';
import 'url_cache.dart';

// 取播放地址/封面/歌词的公共逻辑：等待音源初始化、换源搜索、按音质挑选、逐个来源重试。

/// 换源时的通知回调；带参数表示正在尝试的候选歌曲，不带参数表示开始换源。
typedef OnToggleSource = void Function([MusicInfo? musicInfo]);

/// 什么也不做的 [OnToggleSource]。
void noopToggleSource([MusicInfo? _]) {}

/// 提取错误信息，对应 JS 的 err.message（去掉 Dart 的 `Exception: ` 前缀）。
String errMessage(Object err) {
  final s = err.toString();
  return s.startsWith('Exception: ') ? s.substring(11) : s;
}

/// 取链过程的失败与换源同时写入「错误日志」：iOS 上无法连调试器，靠它定位卡在哪一步。
void _log(Object? msg) {
  // ignore: avoid_print
  print(msg);
  log.warn('[取链] ${msg != null && (msg is Error || msg is Exception) ? errMessage(msg) : msg}');
}

/// 进行中的换源搜索，按歌曲键去重。
final Map<String, Future<List<MusicInfo>>> _getOtherSourcePromises = {};

/// 判断歌词是否带时间标签（区分真正的 LRC 与纯文本）。
final RegExp existTimeExp = RegExp(r'\[\d{1,2}:.*\d{1,4}\]');
/// 换源结果缓存，按歌曲对象身份（而非内容）作键，超过 10 条时整体清空。
final Map<Map<String, dynamic>, List<MusicInfo>> _otherSourceCache = Map.identity();

/// 按歌名、歌手、专辑、时长到各平台搜索同一首歌，返回候选在线歌曲列表。
///
/// [musicInfo] 可以是歌曲信息或下载列表项。相同歌曲的并发请求共享一次搜索，搜索 12 秒超时。
/// 注意 [isRefresh] 目前未被使用。
Future<List<MusicInfo>> getOtherSource(Map<String, dynamic> musicInfo, [bool isRefresh = false]) {
  try {
    final cached = _otherSourceCache[musicInfo];
    if (cached != null) return Future.value(cached);
    final download = musicInfo.containsKey('progress');
    final key = download
        ? 'local_${legacyString(legacyProperty(musicInfo, 'id'))}'
        : '${legacyString(legacyProperty(musicInfo, 'source'))}_${legacyString(legacyProperty(musicInfo, 'id'))}';
    final info = download
        ? legacyProperty(legacyProperty(musicInfo, 'metadata'), 'musicInfo')
        : musicInfo;
    final interval = legacyProperty(info, 'interval');
    final searchMusicInfo = <String, dynamic>{
      'name': legacyProperty(info, 'name'),
      'singer': legacyProperty(info, 'singer'),
      'source': legacyProperty(info, 'source'),
      'albumName': legacyProperty(legacyProperty(info, 'meta'), 'albumName'),
      'interval': legacyNullish(interval) ? '' : interval,
    };
    final pending = _getOtherSourcePromises[key];
    if (pending != null) return pending;

    final search = music_sdk.findMusic(searchMusicInfo).then((otherSource) {
      if (_otherSourceCache.length > 10) _otherSourceCache.clear();
      final source = otherSource.map(toNewMusicInfo).toList();
      _otherSourceCache[musicInfo] = source;
      return source;
    });
    final promise = backgroundDeadline(search, const Duration(seconds: 12), onTimeout: () => throw Exception('find music timeout'))
        .whenComplete(() {
          _getOtherSourcePromises.remove(key);
        });
    _getOtherSourcePromises[key] = promise;
    return promise;
  } catch (error, stack) {
    return Future.error(error, stack);
  }
}

/// 把歌词信息整理成播放器使用的格式 `{lyric, tlyric, rlyric, muselolyric, rawlrcInfo}`。
///
/// 开启简转繁时转换全部歌词，rawlrcInfo 也是转换后的内容；否则补上 rawlrcInfo（已有则原样返回）。
Future<Map<String, dynamic>> buildLyricInfo(Map<String, dynamic> lyricInfo) async {
  if (!legacyTruthy(settingState.setting['player.isS2t'])) {
    if (legacyTruthy(lyricInfo['rawlrcInfo'])) return lyricInfo;
    return {...lyricInfo, 'rawlrcInfo': {...lyricInfo}};
  }
  await initS2T();
  String s2t(dynamic v) => v is String && v.isNotEmpty ? langS2T(v) : '';
  final lyric = s2t(lyricInfo['lyric']);
  final tlyric = s2t(lyricInfo['tlyric']);
  final rlyric = s2t(lyricInfo['rlyric']);
  final muselolyric = s2t(lyricInfo['muselolyric']);
  final rawlrcInfo = {'lyric': lyric, 'tlyric': tlyric, 'rlyric': rlyric, 'muselolyric': muselolyric};
  return {'lyric': lyric, 'tlyric': tlyric, 'rlyric': rlyric, 'muselolyric': muselolyric, 'rawlrcInfo': rawlrcInfo};
}

/// 读取本地歌词缓存；缓存不完整时返回 null 以便重新获取。
///
/// 要求有带时间标签的歌词和翻译字段；网易云与酷狗还要求有罗马音字段（这两个平台提供罗马音）。
Future<Map<String, dynamic>?> getCachedLyricInfo(MusicInfo musicInfo) async {
  final lrcInfo = await data.getPlayerLyric(musicInfo);
  if (existTimeExp.hasMatch(lrcInfo['lyric']?.toString() ?? '') && lrcInfo['tlyric'] != null) {
    if (lrcInfo['rlyric'] == null) {
      if (!['wy', 'kg'].contains(musicInfo.source)) return lrcInfo;
    } else {
      return lrcInfo;
    }
  }
  return null;
}

/// 等待音源初始化的上限。音源脚本迟迟不发 init 时按初始化失败处理，播放器会显示错误并重试或切歌，
/// 而不是一直停在「歌曲链接获取中」。
const _apiInitWaitLimit = Duration(seconds: 30);

/// 等待负责 [source] 的那类源（音乐源或音频源）初始化完成；失败或超时抛 `source init failed`。
Future<void> _checkApiInit([String? source]) async {
  final kind = source == null ? 'music' : userApiKindOfSource(source);
  final inited = await muselo.apiInitFuture(kind).timeout(_apiInitWaitLimit, onTimeout: () {
    _log('等待音源初始化超过 ${_apiInitWaitLimit.inSeconds} 秒');
    return false;
  });
  if (!legacyTruthy(inited)) throw Exception('source init failed');
}

typedef UrlResult = ({dynamic url, String quality, bool isFromCache});

/// 让音源以 `local` 来源直接为本地歌曲取播放地址（固定 128k），非刷新时先查缓存。
Future<UrlResult> getOnlineOtherSourceMusicUrlByLocal(MusicInfo musicInfo, bool isRefresh) async {
  await _checkApiInit();
  const quality = '128k';
  final cachedUrl = isRefresh ? '' : await getUsableCachedMusicUrl(musicInfo, quality);
  if (cachedUrl.isNotEmpty) return (url: cachedUrl, quality: quality, isFromCache: true);

  final fn = sourceApiMethod('local', 'getMusicUrl');
  final r = await fn(toOldMusicInfo(musicInfo), null).promise;
  return (url: legacyProperty(r, 'url'), quality: quality, isFromCache: false);
}

typedef LyricResult = ({dynamic lyricInfo, bool isFromCache});

/// 让音源以 `local` 来源为本地歌曲取歌词，非刷新时先查缓存。
Future<LyricResult> getOnlineOtherSourceLyricByLocal(MusicInfo musicInfo, bool isRefresh) async {
  await _checkApiInit();
  final lyricInfo = await getCachedLyricInfo(musicInfo);
  if (lyricInfo != null && !isRefresh) return (lyricInfo: lyricInfo, isFromCache: true);

  final fn = sourceApiMethod('local', 'getLyric');
  final r = await fn(toOldMusicInfo(musicInfo)).promise;
  return (lyricInfo: r, isFromCache: false);
}

/// 让音源以 `local` 来源为本地歌曲取封面。
Future<({dynamic url})> getOnlineOtherSourcePicByLocal(MusicInfo musicInfo) async {
  await _checkApiInit();
  final fn = sourceApiMethod('local', 'getPic');
  final url = await fn(toOldMusicInfo(musicInfo)).promise;
  return (url: url);
}

/// 高音质候选，从高到低。
// ignore: constant_identifier_names
const TRY_QUALITYS_LIST = ['flac24bit', 'flac', '320k'];

bool _hasQuality(MusicInfo musicInfo, String q) {
  final qs = legacyProperty(legacyProperty(musicInfo, 'meta'), '_qualitys');
  return legacyTruthy(legacyProperty(qs, q));
}

/// 按设置的最高音质 [highQuality] 选出实际播放音质：从它开始往低找，第一个歌曲有提供且当前音源支持的音质；
/// 都没有时为 128k。
String getPlayQuality(String highQuality, MusicInfo musicInfo) {
  var type = '128k';
  final idx = TRY_QUALITYS_LIST.indexOf(highQuality);
  if (idx > -1) {
    final list = muselo.qualityList[musicInfo.source];
    for (final q in TRY_QUALITYS_LIST.sublist(idx)) {
      if (_hasQuality(musicInfo, q) && (!legacyNullish(list) && legacyIncludes(list, q))) {
        type = q;
        break;
      }
    }
  }
  return type;
}

typedef OnlineUrlResult = ({dynamic url, MusicInfo musicInfo, String quality, bool isFromCache});

/// 依次尝试候选歌曲取播放地址，跳过已试过的来源、不受音源支持的来源和没有目标音质的候选。
///
/// 会消耗 [musicInfos]。遇到「请求过于频繁」直接抛出不再换下一个；没有可用候选时抛「换源失败」。
Future<OnlineUrlResult> getOnlineOtherSourceMusicUrl({
  required List<MusicInfo> musicInfos,
  required OnToggleSource onToggleSource,
  required bool isRefresh,
  List<String>? retryedSource,
}) async {
  retryedSource ??= [];
  await _checkApiInit(musicInfos.firstOrNull?.source);

  MusicInfo? musicInfo;
  String? itemQuality;
  while (musicInfos.isNotEmpty) {
    musicInfo = musicInfos.removeAt(0);
    if (retryedSource.contains(musicInfo.source)) {
      musicInfo = null;
      continue;
    }
    retryedSource.add(musicInfo.source);
    if (!assertApiSupport(musicInfo.source)) {
      musicInfo = null;
      continue;
    }
    itemQuality = getPlayQuality(settingState.setting['player.playQuality'].toString(), musicInfo);
    if (!_hasQuality(musicInfo, itemQuality)) {
      musicInfo = null;
      continue;
    }
    _log('try toggle to: ${musicInfo.source} ${musicInfo.name} ${musicInfo.singer} ${musicInfo.interval}');
    onToggleSource(musicInfo);
    break;
  }
  if (musicInfo == null || itemQuality == null || itemQuality.isEmpty) throw Exception(i18n.t('toggle_source_failed'));

  final cachedUrl = isRefresh ? '' : await getUsableCachedMusicUrl(musicInfo, itemQuality);
  if (cachedUrl.isNotEmpty) return (url: cachedUrl, musicInfo: musicInfo, quality: itemQuality, isFromCache: true);

  try {
    final r = await music_sdk.musicSdk[musicInfo.source]!.getMusicUrl(toOldMusicInfo(musicInfo), itemQuality).promise;
    return (url: legacyProperty(r, 'url'), musicInfo: musicInfo, quality: (r['type'] ?? itemQuality).toString(), isFromCache: false);
  } catch (err) {
    if (errMessage(err) == RequestMsg.tooManyRequests) rethrow;
    _log(err);
    return getOnlineOtherSourceMusicUrl(musicInfos: musicInfos, onToggleSource: onToggleSource, isRefresh: isRefresh, retryedSource: retryedSource);
  }
}

/// 获取在线歌曲的播放地址；失败且 [allowToggleSource] 为 true 时换源重试（请求过于频繁时除外）。
Future<OnlineUrlResult> handleGetOnlineMusicUrl({
  required MusicInfo musicInfo,
  required bool isRefresh,
  required bool allowToggleSource,
  required OnToggleSource onToggleSource,
}) async {
  await _checkApiInit(musicInfo.source);
  final targetQuality = getPlayQuality(settingState.setting['player.playQuality'].toString(), musicInfo);
  try {
    final sdk = music_sdk.musicSdk[musicInfo.source];
    if (sdk == null) throw Exception('source not found: ${musicInfo.source}');
    final r = await sdk.getMusicUrl(toOldMusicInfo(musicInfo), targetQuality).promise;
    return (url: legacyProperty(r, 'url'), musicInfo: musicInfo, quality: (r['type'] ?? targetQuality).toString(), isFromCache: false);
  } catch (err) {
    _log(err);
    if (!allowToggleSource || errMessage(err) == RequestMsg.tooManyRequests) rethrow;
    onToggleSource();
    final otherSource = await getOtherSource(musicInfo);
    if (otherSource.isNotEmpty) {
      return getOnlineOtherSourceMusicUrl(
        musicInfos: [...otherSource],
        onToggleSource: onToggleSource,
        isRefresh: isRefresh,
        retryedSource: [musicInfo.source],
      );
    }
    rethrow;
  }
}

typedef OnlinePicResult = ({dynamic url, MusicInfo musicInfo, bool isFromCache});

/// 依次尝试候选歌曲取封面，跳过已试过的来源；非刷新时优先用候选自带的封面地址。
Future<OnlinePicResult> getOnlineOtherSourcePicUrl({
  required List<MusicInfo> musicInfos,
  required OnToggleSource onToggleSource,
  required bool isRefresh,
  List<String>? retryedSource,
}) async {
  retryedSource ??= [];
  MusicInfo? musicInfo;
  while (musicInfos.isNotEmpty) {
    musicInfo = musicInfos.removeAt(0);
    if (retryedSource.contains(musicInfo.source)) {
      musicInfo = null;
      continue;
    }
    retryedSource.add(musicInfo.source);
    _log('try toggle to: ${musicInfo.source} ${musicInfo.name} ${musicInfo.singer} ${musicInfo.interval}');
    onToggleSource(musicInfo);
    break;
  }
  if (musicInfo == null) throw Exception(i18n.t('toggle_source_failed'));

  final picUrl = musicInfo.meta['picUrl'];
  if (legacyTruthy(picUrl) && !isRefresh) return (musicInfo: musicInfo, url: picUrl, isFromCache: true);

  try {
    final url = await music_sdk.musicSdk[musicInfo.source]!.getPic(toOldMusicInfo(musicInfo));
    return (musicInfo: musicInfo, url: url, isFromCache: false);
  } catch (err) {
    _log(err);
    return getOnlineOtherSourcePicUrl(musicInfos: musicInfos, onToggleSource: onToggleSource, isRefresh: isRefresh, retryedSource: retryedSource);
  }
}

/// 获取在线歌曲封面；失败且 [allowToggleSource] 为 true 时换源重试。
Future<OnlinePicResult> handleGetOnlinePicUrl({
  required MusicInfo musicInfo,
  required OnToggleSource onToggleSource,
  required bool isRefresh,
  required bool allowToggleSource,
}) async {
  try {
    final sdk = music_sdk.musicSdk[musicInfo.source];
    if (sdk == null) throw Exception('source not found: ${musicInfo.source}');
    final url = await sdk.getPic(toOldMusicInfo(musicInfo));
    return (musicInfo: musicInfo, url: url, isFromCache: false);
  } catch (err) {
    _log(err);
    if (!allowToggleSource) rethrow;
    onToggleSource();
    final otherSource = await getOtherSource(musicInfo);
    if (otherSource.isNotEmpty) {
      return getOnlineOtherSourcePicUrl(
        musicInfos: [...otherSource],
        onToggleSource: onToggleSource,
        isRefresh: isRefresh,
        retryedSource: [musicInfo.source],
      );
    }
    rethrow;
  }
}

typedef OnlineLyricResult = ({Map<String, dynamic> lyricInfo, MusicInfo musicInfo, bool isFromCache});

/// 依次尝试候选歌曲取歌词（必须带时间标签），跳过已试过的来源；非刷新时先查候选的本地缓存。
Future<OnlineLyricResult> getOnlineOtherSourceLyricInfo({
  required List<MusicInfo> musicInfos,
  required OnToggleSource onToggleSource,
  required bool isRefresh,
  List<String>? retryedSource,
}) async {
  retryedSource ??= [];
  MusicInfo? musicInfo;
  while (musicInfos.isNotEmpty) {
    musicInfo = musicInfos.removeAt(0);
    if (retryedSource.contains(musicInfo.source)) {
      musicInfo = null;
      continue;
    }
    retryedSource.add(musicInfo.source);
    _log('try toggle to: ${musicInfo.source} ${musicInfo.name} ${musicInfo.singer} ${musicInfo.interval}');
    onToggleSource(musicInfo);
    break;
  }
  if (musicInfo == null) throw Exception(i18n.t('toggle_source_failed'));

  if (!isRefresh) {
    final lyricInfo = await getCachedLyricInfo(musicInfo);
    if (lyricInfo != null) return (musicInfo: musicInfo, lyricInfo: lyricInfo, isFromCache: true);
  }

  try {
    final lyricInfo = await music_sdk.musicSdk[musicInfo.source]!.getLyric(toOldMusicInfo(musicInfo)).promise;
    if (!existTimeExp.hasMatch(lyricInfo['lyric']?.toString() ?? '')) throw Exception('failed');
    return (lyricInfo: lyricInfo, musicInfo: musicInfo, isFromCache: false);
  } catch (err) {
    _log(err);
    return getOnlineOtherSourceLyricInfo(musicInfos: musicInfos, onToggleSource: onToggleSource, isRefresh: isRefresh, retryedSource: retryedSource);
  }
}

/// 获取在线歌词（必须带时间标签）；失败且 [allowToggleSource] 为 true 时换源重试。
Future<OnlineLyricResult> handleGetOnlineLyricInfo({
  required MusicInfo musicInfo,
  required OnToggleSource onToggleSource,
  required bool isRefresh,
  required bool allowToggleSource,
}) async {
  try {
    final sdk = music_sdk.musicSdk[musicInfo.source];
    if (sdk == null) throw Exception('source not found: ${musicInfo.source}');
    final lyricInfo = await sdk.getLyric(toOldMusicInfo(musicInfo)).promise;
    if (!existTimeExp.hasMatch(lyricInfo['lyric']?.toString() ?? '')) throw Exception('failed');
    return (musicInfo: musicInfo, lyricInfo: lyricInfo, isFromCache: false);
  } catch (err) {
    _log(err);
    if (!allowToggleSource) rethrow;
    onToggleSource();
    final otherSource = await getOtherSource(musicInfo);
    if (otherSource.isNotEmpty) {
      return getOnlineOtherSourceLyricInfo(
        musicInfos: [...otherSource],
        onToggleSource: onToggleSource,
        isRefresh: isRefresh,
        retryedSource: [musicInfo.source],
      );
    }
    rethrow;
  }
}
