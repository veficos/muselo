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

typedef OnToggleSource = void Function([MusicInfo? musicInfo]);
void noopToggleSource([MusicInfo? _]) {}

/// 提取错误信息（对应 JS err.message）
String errMessage(Object err) {
  final s = err.toString();
  return s.startsWith('Exception: ') ? s.substring(11) : s;
}

/// 取链过程的失败与换源也写入「错误日志」，iOS 上无法连调试器时靠它定位卡在哪一步。
void _log(Object? msg) {
  // ignore: avoid_print
  print(msg);
  log.warn('[取链] ${msg != null && (msg is Error || msg is Exception) ? errMessage(msg) : msg}');
}

final Map<String, Future<List<MusicInfo>>> _getOtherSourcePromises = {};
final RegExp existTimeExp = RegExp(r'\[\d{1,2}:.*\d{1,4}\]');
final Map<Map<String, dynamic>, List<MusicInfo>> _otherSourceCache = Map.identity();

/// musicInfo: Muselo.Music.MusicInfo | Muselo.Download.ListItem，返回 Muselo.Music.MusicInfoOnline[]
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

/// lyricInfo: Muselo.Music.LyricInfo（可含 rawlrcInfo），返回 Muselo.Player.LyricInfo {lyric, tlyric, rlyric, muselolyric, rawlrcInfo}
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

/// 音源脚本迟迟不发 init 时不无限等待：超时按初始化失败处理，播放器会显示错误并重试/切歌，
/// 而不是一直停在「歌曲链接获取中」。
const _apiInitWaitLimit = Duration(seconds: 30);

/// 等待负责 [source] 的那类源（音乐源或音频源）初始化完成。
Future<void> _checkApiInit([String? source]) async {
  final kind = source == null ? 'music' : userApiKindOfSource(source);
  final inited = await muselo.apiInitFuture(kind).timeout(_apiInitWaitLimit, onTimeout: () {
    _log('等待音源初始化超过 ${_apiInitWaitLimit.inSeconds} 秒');
    return false;
  });
  if (!legacyTruthy(inited)) throw Exception('source init failed');
}

typedef UrlResult = ({dynamic url, String quality, bool isFromCache});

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

Future<LyricResult> getOnlineOtherSourceLyricByLocal(MusicInfo musicInfo, bool isRefresh) async {
  await _checkApiInit();
  final lyricInfo = await getCachedLyricInfo(musicInfo);
  if (lyricInfo != null && !isRefresh) return (lyricInfo: lyricInfo, isFromCache: true);

  final fn = sourceApiMethod('local', 'getLyric');
  final r = await fn(toOldMusicInfo(musicInfo)).promise;
  return (lyricInfo: r, isFromCache: false);
}

Future<({dynamic url})> getOnlineOtherSourcePicByLocal(MusicInfo musicInfo) async {
  await _checkApiInit();
  final fn = sourceApiMethod('local', 'getPic');
  final url = await fn(toOldMusicInfo(musicInfo)).promise;
  return (url: url);
}

// ignore: constant_identifier_names
const TRY_QUALITYS_LIST = ['flac24bit', 'flac', '320k'];

bool _hasQuality(MusicInfo musicInfo, String q) {
  final qs = legacyProperty(legacyProperty(musicInfo, 'meta'), '_qualitys');
  return legacyTruthy(legacyProperty(qs, q));
}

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

/// 获取在线音乐URL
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

/// 获取在线歌曲封面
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

/// 获取在线歌词信息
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
