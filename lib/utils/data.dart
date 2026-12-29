import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint;

import '../config/constant.dart';
import '../config/legacy_values.dart' show legacyTruthy, legacyTrim, legacyNumberString;
import '../lang/i18n.dart';
import '../models/types.dart';
import '../plugins/storage.dart';
import 'common.dart';
import 'legacy_array.dart';
import 'legacy_map.dart' show legacySameValueZero;
import 'plugin_folders.dart';
import 'legacy_undefined.dart';
import 'legacy_string.dart' show legacyString, legacyJsonEqual;

// 应用数据的持久化访问层（基于 plugins/storage 的键值存储）：列表与歌曲、搜索 / 歌单 / 排行榜设置、
// 播放地址与歌词缓存、同步配置、自定义源及主题 / 均衡器脚本数据。
// 频繁变化的数据先改内存缓存，再经节流（多为 1s）落盘；读取接口多返回副本。

const _fontSizeKey = StorageDataPrefix.fontSize;
const _playInfoStorageKey = StorageDataPrefix.playInfo;
const _userListKey = StorageDataPrefix.userList;
const _viewPrevStateKey = StorageDataPrefix.viewPrevState;
const _listScrollPositionKey = StorageDataPrefix.listScrollPosition;
const _listUpdateInfoKey = StorageDataPrefix.listUpdateInfo;
const _ignoreVersionKey = StorageDataPrefix.ignoreVersion;
const _ignoreVersionFailTipTimeKey =
    StorageDataPrefix.ignoreVersionFailTipTimeKey;
const _searchSettingKey = StorageDataPrefix.searchSetting;
const _searchHistoryListKey = StorageDataPrefix.searchHistoryList;
const _songListSettingKey = StorageDataPrefix.songListSetting;
const _leaderboardSettingKey = StorageDataPrefix.leaderboardSetting;
const _listPrevSelectIdKey = StorageDataPrefix.listPrevSelectId;
const _syncAuthKeyPrefix = StorageDataPrefix.syncAuthKey;
const _syncHostPrefix = StorageDataPrefix.syncHost;
const _syncHostHistoryPrefix = StorageDataPrefix.syncHostHistory;
const _listPrefix = StorageDataPrefix.list;
const _dislikeListPrefix = StorageDataPrefix.dislikeList;
const _userApiPrefix = StorageDataPrefix.userApi;
const _openStoragePathPrefix = StorageDataPrefix.openStoragePath;

Map<String, dynamic>? _listPosition;
dynamic _listPrevSelectId;
Map<String, dynamic>? _listUpdateInfo;
Map<String, dynamic>? _searchSetting;
Map<String, dynamic>? _songListSetting;
Map<String, dynamic>? _leaderboardSetting;
List<String>? _searchHistoryList;

final _saveListPositionThrottle = throttle(
  (_) => saveData(_listScrollPositionKey, _listPosition),
  1000,
);
final _saveSearchSettingThrottle = throttle(
  (_) => saveData(_searchSettingKey, _searchSetting),
  1000,
);
final _saveSearchHistoryThrottle = throttle(
  (_) => saveData(_searchHistoryListKey, _searchHistoryList),
  1000,
);
final _saveSongListSettingThrottle = throttle(
  (_) => saveData(_songListSettingKey, _songListSetting),
  1000,
);
final _saveLeaderboardSettingThrottle = throttle(
  (_) => saveData(_leaderboardSettingKey, _leaderboardSetting),
  1000,
);
final _saveViewPrevStateThrottle = throttle(
  (args) => saveData(_viewPrevStateKey, args![0]),
  1000,
);

/// 全局字号缩放，默认 1。
Future<double> getFontSize() async =>
    ((await getData<num>(_fontSizeKey)) ?? 1).toDouble();
Future<void> saveFontSize(double size) => saveData(_fontSizeKey, size);

Future<void> _initPosition() async {
  _listPosition ??= asMap(await getData<dynamic>(_listScrollPositionKey));
}

/// 列表 [id] 上次的滚动位置；没有记录时为 0。
Future<double> getListPosition(dynamic id) async {
  await _initPosition();
  return ((_listPosition![legacyString(id)] as num?) ?? 0).toDouble();
}

Future<void> saveListPosition(dynamic id, [double? position]) async {
  await _initPosition();
  _listPosition![legacyString(id)] = position ?? 0;
  _saveListPositionThrottle();
}

Future<void> removeListPosition(dynamic id) async {
  await _initPosition();
  _listPosition!.remove(legacyString(id));
  _saveListPositionThrottle();
}

/// 只保留 [ids] 中列表的滚动位置，其余删除。
Future<void> overwriteListPosition(List<dynamic> ids) async {
  await _initPosition();
  _listPosition!.removeWhere((k, v) => !ids.any((id) => legacySameValueZero(id, k)));
  _saveListPositionThrottle();
}

final _saveListPrevSelectIdThrottle = throttle(
  (_) => saveData(_listPrevSelectIdKey, _listPrevSelectId),
  200,
);
/// 上次选中的「我的列表」id；没有记录或为假值时为默认列表。
Future<dynamic> getListPrevSelectId() async {
  if (legacyNullish(_listPrevSelectId)) {
    final stored = await getData<dynamic>(_listPrevSelectIdKey);
    _listPrevSelectId = legacyNullish(stored) ? ListIds.defaultList : stored;
  }
  return legacyTruthy(_listPrevSelectId) ? _listPrevSelectId : ListIds.defaultList;
}

void saveListPrevSelectId(dynamic id) {
  _listPrevSelectId = id;
  _saveListPrevSelectIdThrottle();
}

final _saveListUpdateInfoThrottle = throttle(
  (_) => saveData(_listUpdateInfoKey, _listUpdateInfo),
  1000,
);
Future<void> _initListUpdateInfo() async {
  _listUpdateInfo ??= asMap(await getData<dynamic>(_listUpdateInfoKey));
}

/// 记录在线歌单 [id] 的最后更新时间（毫秒）。
Future<void> setListUpdateTime(String id, int time) async {
  await _initListUpdateInfo();
  final targetInfo = asMap(
    _listUpdateInfo![id] ?? {'updateTime': 0, 'isAutoUpdate': false},
  );
  targetInfo['updateTime'] = time;
  _listUpdateInfo![id] = targetInfo;
  _saveListUpdateInfoThrottle();
}

Future<void> removeListUpdateInfo(dynamic id) async {
  await _initListUpdateInfo();
  _listUpdateInfo!.remove(legacyString(id));
  _saveListUpdateInfoThrottle();
}

/// 只保留 [ids] 中列表的更新信息，其余删除。
Future<void> overwriteListUpdateInfo(List<dynamic> ids) async {
  await _initListUpdateInfo();
  _listUpdateInfo!.removeWhere((k, v) => !ids.any((id) => legacySameValueZero(id, k)));
  _saveListUpdateInfoThrottle();
}

bool _ignoreVersionLoaded = false;
String? _ignoreVersion;
/// 保存用户忽略的更新版本；null 表示清除。
void saveIgnoreVersion(String? version) {
  _ignoreVersion = version;
  _ignoreVersionLoaded = true;
  if (version == null) {
    removeData(_ignoreVersionKey);
  } else {
    saveData(_ignoreVersionKey, version);
  }
}

/// 用户忽略的更新版本号，首次读取后缓存在内存。
Future<String?> getIgnoreVersion() async {
  if (!_ignoreVersionLoaded) {
    _ignoreVersion = await getData<String>(_ignoreVersionKey);
    _ignoreVersionLoaded = true;
  }
  return _ignoreVersion;
}

bool _ignoreVersionFailTipTimeLoaded = false;
int? _ignoreVersionFailTipTime;
/// 保存「更新检查失败提示」被忽略的时间；null 表示清除。
void saveIgnoreVersionFailTipTime(int? time) {
  _ignoreVersionFailTipTime = time;
  _ignoreVersionFailTipTimeLoaded = true;
  if (time == null) {
    removeData(_ignoreVersionFailTipTimeKey);
  } else {
    saveData(_ignoreVersionFailTipTimeKey, time);
  }
}

Future<int?> getIgnoreVersionFailTipTime() async {
  if (!_ignoreVersionFailTipTimeLoaded) {
    _ignoreVersionFailTipTime = (await getData<num>(
      _ignoreVersionFailTipTimeKey,
    ))?.toInt();
    _ignoreVersionFailTipTimeLoaded = true;
  }
  return _ignoreVersionFailTipTime;
}

// '' 表示尚未从存储读取，null 表示没有记录。
String? _openStoragePath = '';
/// 保存上次打开的存储路径；传空串清除记录。
Future<void> saveOpenStoragePath(String path) async {
  if (path.isNotEmpty) {
    _openStoragePath = path;
    await saveData(_openStoragePathPrefix, path);
  } else {
    if (_openStoragePath == null || _openStoragePath!.isEmpty) return;
    _openStoragePath = null;
    await removeData(_openStoragePathPrefix);
  }
}

/// 上次打开的存储路径；没有记录时为 null。
Future<String?> getOpenStoragePath() async {
  if (_openStoragePath == '') {
    _openStoragePath = await getData<String>(_openStoragePathPrefix);
  }
  return _openStoragePath;
}

/// 搜索设置（副本），缺省为 DefaultSetting.search。
Future<Map<String, dynamic>> getSearchSetting() async {
  if (_searchSetting == null) {
    final stored = await getData<dynamic>(_searchSettingKey);
    _searchSetting = Map<String, dynamic>.from(stored is Map ? stored : DefaultSetting.search);
  }
  return {..._searchSetting!};
}

/// 合并保存搜索设置；只有 source、type、temp_source 之一有实际变化时才落盘。
Future<void> saveSearchSetting(Map<String, dynamic> setting) async {
  if (_searchSetting == null) await getSearchSetting();
  var requiredSave = false;
  if (legacyTruthy(setting['source']) &&
      !legacyJsonEqual(_searchSetting!['source'], setting['source'])) {
    requiredSave = true;
  }
  if (legacyTruthy(setting['type']) &&
      !legacyJsonEqual(_searchSetting!['type'], setting['type'])) {
    requiredSave = true;
  }
  if (legacyTruthy(setting['temp_source']) &&
      !legacyJsonEqual(
        _searchSetting!['temp_source'],
        setting['temp_source'],
      )) {
    requiredSave = true;
  }
  if (!requiredSave) return;
  _searchSetting = {..._searchSetting!, ...setting};
  _saveSearchSettingThrottle();
}

Future<List<String>> getSearchHistory() async {
  _searchHistoryList ??= ((await getData<List>(_searchHistoryListKey)) ?? [])
      .map((e) => e.toString())
      .toList();
  return [..._searchHistoryList!];
}

Future<void> saveSearchHistory(List<String> historyList) async {
  _searchHistoryList = historyList;
  _saveSearchHistoryThrottle();
}

/// 歌单页设置（副本），缺省为 DefaultSetting.songList。
Future<Map<String, dynamic>> getSongListSetting() async {
  if (_songListSetting == null) {
    final d = await getData<dynamic>(_songListSettingKey);
    _songListSetting = d is Map ? asMap(d) : DefaultSetting.songList;
  }
  return {..._songListSetting!};
}

/// 把 [setting] 合并进歌单页设置并节流落盘。
Future<void> saveSongListSetting(Map<String, dynamic> setting) async {
  if (_songListSetting == null) await getSongListSetting();
  _songListSetting!.addAll(setting);
  _saveSongListSettingThrottle();
}

/// 排行榜页设置（副本），缺省为 DefaultSetting.leaderboard。
Future<Map<String, dynamic>> getLeaderboardSetting() async {
  if (_leaderboardSetting == null) {
    final d = await getData<dynamic>(_leaderboardSettingKey);
    _leaderboardSetting = d is Map ? asMap(d) : DefaultSetting.leaderboard;
  }
  return {..._leaderboardSetting!};
}

Future<void> saveLeaderboardSetting(Map<String, dynamic> setting) async {
  if (_leaderboardSetting == null) await getLeaderboardSetting();
  _leaderboardSetting!.addAll(setting);
  _saveLeaderboardSettingThrottle();
}

/// 上次所在的界面状态，用于启动时恢复。
Future<Map<String, dynamic>> getViewPrevState() async {
  final d = await getData<dynamic>(_viewPrevStateKey);
  return d is Map ? asMap(d) : DefaultSetting.viewPrevState;
}

void saveViewPrevState(Map<String, dynamic> state) =>
    _saveViewPrevStateThrottle([state]);

final _idFixRxp = RegExp(r'\.0$');

/// 读取「我的列表」信息。旧数据里数字 id 被存成了 '123.0' 形式的 sourceListId，读取时去掉 '.0'。
Future<List<Map<String, dynamic>>> getUserLists() async {
  final list = asMapList(await getData<dynamic>(_userListKey));
  for (final info in list) {
    final sid = info['sourceListId'];
    if (sid is String && sid.endsWith('.0')) {
      info['sourceListId'] = sid.replaceFirst(_idFixRxp, '');
    }
  }
  return list;
}

/// 保存「我的列表」信息。
Future<void> saveUserList(List<Map<String, dynamic>> listInfo) =>
    saveData(_userListKey, listInfo);

/// 读取列表 [listId] 内的歌曲。
Future<List<Map<String, dynamic>>> getListMusics(dynamic listId) async =>
    asMapList(await getData<dynamic>(_listPrefix + legacyString(listId)));

/// 保存一个或多个列表的歌曲；多个时批量写入。
Future<void> saveListMusics(
  List<({dynamic id, List<Map<String, dynamic>> musics})> listData,
) async {
  if (listData.length > 1) {
    await saveDataMultiple(
      listData.map((l) => MapEntry(_listPrefix + legacyString(l.id), l.musics)).toList(),
    );
  } else if (listData.isNotEmpty) {
    final list = listData[0];
    await saveData(_listPrefix + legacyString(list.id), list.musics);
  }
}

/// 删除一个或多个列表的歌曲数据。
Future<void> removeListMusics(List<dynamic> ids) async {
  if (ids.length > 1) {
    await removeDataMultiple(ids.map((id) => _listPrefix + legacyString(id)).toList());
  } else if (ids.isNotEmpty) {
    await removeData(_listPrefix + legacyString(ids[0]));
  }
}

/// 播放地址缓存涉及的全部音质。
const qualitys = ['128k', '320k', 'flac', 'flac24bit'];
/// 歌曲是否缓存了任一音质的播放地址。
Future<bool> hasMusicUrlByMusic(MusicInfo musicInfo) async {
  final urls = await getDataMultiple(
    qualitys
        .map(
          (q) =>
              '${StorageDataPrefix.musicUrl}${legacyString(legacyProperty(musicInfo, 'id'))}_$q',
        )
        .toList(),
  );
  return urls.any((u) => legacyTruthy(u.value));
}

/// 清除歌曲全部音质的播放地址缓存。
Future<void> clearMusicUrlByMusic(MusicInfo musicInfo) => removeDataMultiple(
  qualitys
      .map(
        (q) =>
            '${StorageDataPrefix.musicUrl}${legacyString(legacyProperty(musicInfo, 'id'))}_$q',
      )
      .toList(),
);

String _musicUrlKey(MusicInfo musicInfo, String type) =>
    '${StorageDataPrefix.musicUrl}${legacyString(legacyProperty(musicInfo, 'id'))}_$type';

/// 缓存的播放地址与保存时间（毫秒时间戳）；没有缓存时为 null。
/// 旧版本只存了地址字符串，此时 savedAt 为 null。
Future<({String url, int? savedAt})?> getMusicUrlEntry(MusicInfo musicInfo, String type) async {
  final value = await getData<dynamic>(_musicUrlKey(musicInfo, type));
  if (value is Map) {
    final url = legacyString(value['url'] ?? '');
    return url.isEmpty ? null : (url: url, savedAt: (value['time'] as num?)?.toInt());
  }
  if (!legacyTruthy(value)) return null;
  return (url: legacyString(value), savedAt: null);
}

/// 缓存的播放地址（不判断是否过期）；没有时为空字符串。判断能否直接播放请用 core/music/url_cache.dart。
Future<dynamic> getMusicUrl(MusicInfo musicInfo, String type) async =>
    (await getMusicUrlEntry(musicInfo, type))?.url ?? '';

/// 保存播放地址及当前时间，后者用于判断地址是否过期。
Future<void> saveMusicUrl(
  MusicInfo musicInfo,
  String type,
  dynamic url,
) => saveData(_musicUrlKey(musicInfo, type), {
  'url': legacyString(url),
  'time': DateTime.now().millisecondsSinceEpoch,
});
/// 清除播放地址缓存；[keys] 为空时清除全部。
Future<void> clearMusicUrl([List<String>? keys]) async {
  keys ??= (await getAllKeys())
      .where((k) => k.startsWith(StorageDataPrefix.musicUrl))
      .toList();
  await removeDataMultiple(keys);
}

/// 保存歌曲的原始歌词。
Future<void> saveLyric(
  MusicInfo musicInfo,
  Map<String, dynamic> lyricInfo,
) => saveData(
  '${StorageDataPrefix.lyric}${legacyString(legacyProperty(musicInfo, 'id'))}',
  lyricInfo,
);
/// 清除歌词缓存；[keys] 为空时清除全部。
Future<void> clearLyric([List<String>? keys]) async {
  keys ??= (await getAllKeys())
      .where((k) => k.startsWith(StorageDataPrefix.lyric))
      .toList();
  await removeDataMultiple(keys);
}

/// 读取播放器用的歌词信息（LyricInfo 结构）：有用户编辑过的歌词时优先使用，`rawlrcInfo` 总是原始歌词。
Future<Map<String, dynamic>> getPlayerLyric(MusicInfo musicInfo) async {
  final r = await getDataMultiple([
    '${StorageDataPrefix.lyric}${legacyString(legacyProperty(musicInfo, 'id'))}',
    '${StorageDataPrefix.lyric}${legacyString(legacyProperty(musicInfo, 'id'))}_edited',
  ]);
  final lyricInfo = r[1].value is Map
      ? asMap(r[1].value)
      : <String, dynamic>{'lyric': ''};
  final rawLyricInfo = r[0].value is Map
      ? asMap(r[0].value)
      : <String, dynamic>{'lyric': ''};
  return (lyricInfo['lyric'] ?? '') != ''
      ? {...lyricInfo, 'rawlrcInfo': rawLyricInfo}
      : {...rawLyricInfo, 'rawlrcInfo': rawLyricInfo};
}

/// 清除换源结果缓存；[keys] 为空时清除全部。
Future<void> clearOtherSource([List<String>? keys]) async {
  keys ??= (await getAllKeys())
      .where((k) => k.startsWith(StorageDataPrefix.musicOtherSource))
      .toList();
  await removeDataMultiple(keys);
}

/// 读取「不喜欢」规则文本。
Future<String> getDislikeListRules() async =>
    (await getData<String>(_dislikeListPrefix)) ?? '';

/// 保存「不喜欢」规则文本。
Future<void> saveDislikeListRules(String rules) =>
    saveData(_dislikeListPrefix, rules);

/// 元数据缓存（换源结果、歌词）的存储键分类。
class MetaCacheInfo {
  final List<String> otherSourceKeys = [];
  final List<String> lyricKeys = [];
}

Future<MetaCacheInfo> getMetaCache() async {
  final keys = await getAllKeys();
  final info = MetaCacheInfo();
  for (final key in keys) {
    if (key.startsWith(StorageDataPrefix.musicOtherSource)) {
      info.otherSourceKeys.add(key);
    } else if (key.startsWith(StorageDataPrefix.lyric)) {
      info.lyricKeys.add(key);
    }
  }
  return info;
}

/// 保存当前播放信息，供下次启动恢复。
Future<void> savePlayInfo(Map<String, dynamic> playInfo) =>
    saveData(_playInfoStorageKey, playInfo);

/// 上次退出时的播放信息。
Future<dynamic> getPlayInfo() async {
  return getData<dynamic>(_playInfoStorageKey);
}


/// 同步服务器 [serverId] 的认证信息；没有时为 null。
Future<dynamic> getSyncAuthKey(String serverId) async {
  final keys = await getData<dynamic>(_syncAuthKeyPrefix);
  if (!legacyTruthy(keys)) return null;
  final value = legacyProperty(keys, serverId);
  return legacyNullish(value) ? null : value;
}

Future<void> setSyncAuthKey(String serverId, dynamic info) async {
  final raw = await getData<dynamic>(_syncAuthKeyPrefix);
  final keys = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  keys[serverId] = info;
  await saveData(_syncAuthKeyPrefix, keys);
}

dynamic _syncHostInfo = legacyUndefined;
/// 当前同步服务器地址；存储里是对象 / 数组等异常值时视为空串。
Future<dynamic> getSyncHost() async {
  if (_syncHostInfo is LegacyUndefined) {
    _syncHostInfo = await getData<dynamic>(_syncHostPrefix) ?? '';
    if (_syncHostInfo is Map || _syncHostInfo is List) _syncHostInfo = '';
  }
  return _syncHostInfo;
}

Future<void> setSyncHost(dynamic host) async {
  _syncHostInfo = host;
  await saveData(_syncHostPrefix, host);
}

dynamic _syncHostHistory = legacyUndefined;
/// 同步服务器地址历史；首项不是字符串的旧格式数据被丢弃。
Future<dynamic> getSyncHostHistory() async {
  if (_syncHostHistory is LegacyUndefined) {
    _syncHostHistory =
        await getData<dynamic>(_syncHostHistoryPrefix) ?? <dynamic>[];
    if (legacyTruthy(legacyProperty(_syncHostHistory, 'length')) &&
        legacyProperty(_syncHostHistory, '0') is! String) {
      _syncHostHistory = <dynamic>[];
    }
  }
  return _syncHostHistory;
}

/// 把地址加到历史开头（已存在则忽略），最多保留 20 条。
Future<void> addSyncHostHistory(dynamic host) async {
  final value = await getSyncHostHistory();
  if (value is! List) throw ArgumentError('History has no some method');
  var h = value;
  if (h.any((item) => legacyJsonEqual(item, host))) return;
  h.insert(0, host);
  if (h.length > 20) {
    h = h.sublist(0, 20);
  }
  await saveData(_syncHostHistoryPrefix, h);
}

Future<void> removeSyncHostHistory(dynamic index) async {
  final h = _syncHostHistory;
  if (h is! List) throw ArgumentError('History has no splice method');
  legacyRemoveAt(h, index);
  await saveData(_syncHostHistoryPrefix, h);
}

List<Map<String, dynamic>> _userApis = [];

/// 读取自定义源列表（只含元数据）。脚本正文存放在插件文件夹 `Plugins/<种类>-source/*.js`，记录的 `file` 为相对路径。
/// 插件文件夹可用时，先把旧版存在数据库里的脚本迁进文件夹，再与文件夹同步（新放入、被删除或被修改的文件）。
Future<List<Map<String, dynamic>>> getUserApiList() async {
  _userApis = asMapList(await getData<dynamic>(_userApiPrefix));
  var updated = false;
  for (final info in _userApis) {
    if (!legacyNullish(legacyProperty(info, 'script'))) {
      info.remove('script');
      updated = true;
    }
  }
  if (pluginFoldersReady) {
    final removeKeys = <String>[];
    for (final info in [..._userApis]) {
      if (info['file'] is String) continue;
      final id = info['id'].toString();
      final script = (await getData<dynamic>('$_userApiPrefix$id'))?.toString() ?? '';
      removeKeys.add('$_userApiPrefix$id');
      updated = true;
      if (script.isEmpty) {
        _userApis.remove(info);
        continue;
      }
      // 旧版本保存的源没有种类字段：从脚本头补上 `type`（音频源脚本标有 `@type audio`）。
      if (!info.containsKey('type')) {
        var type = '';
        try {
          type = _scriptHeaderInfo(script)['type'] ?? '';
        } catch (_) {}
        info['type'] = type;
      }
      final rel = newPluginRel(PluginKind.ofSourceType(info['type']?.toString()), id, taken: _userApiFiles());
      await writePluginFile(rel, script);
      info['file'] = rel;
      await _stampUserApiFile(info, script);
    }
    if (updated) await saveData(_userApiPrefix, _userApis);
    if (removeKeys.isNotEmpty) await removeDataMultiple(removeKeys);
    await syncUserApiFiles();
  } else if (updated) {
    await saveData(_userApiPrefix, _userApis);
  }
  return [..._userApis];
}

Set<String> _userApiFiles() => {for (final a in _userApis) if (a['file'] is String) a['file'] as String};

// 用「大小:修改时间」做廉价的变更检测，只有它变了才读文件比哈希。
Future<String> _fileStamp(File f) async {
  final s = await f.stat();
  return '${s.size}:${s.modified.millisecondsSinceEpoch}';
}

Future<void> _stampUserApiFile(Map<String, dynamic> info, String script) async {
  info['fileHash'] = pluginTextHash(script);
  try {
    info['fileStamp'] = await _fileStamp(pluginFileOf(info['file'] as String));
  } catch (_) {}
}

/// [syncUserApiFiles] 的结果。
class UserApiFileSync {
  /// 新放入文件夹而新增的源 id。
  final added = <String>[];
  /// 文件内容变化、需要重新加载脚本的源 id。
  final changed = <String>[];
  /// 因文件被删除而移除的源记录。
  final removed = <Map<String, dynamic>>[];
  bool get isEmpty => added.isEmpty && changed.isEmpty && removed.isEmpty;
}

// 脚本头无效且已记录过日志的文件（路径#内容哈希），避免每次扫描重复输出。
final _rejectedUserApiFiles = <String>{};

/// 让源列表与音乐源、音频源、平台源文件夹保持一致：新放入的 .js 加为源（种类以脚本头 `@type` 为准，缺省按所在文件夹），
/// 文件被删除则移除对应的源，文件被修改则按新脚本头更新名称等信息。
/// 正在写入（`pendingPluginWrites`）的文件跳过，避免把应用自己写了一半的文件当成用户改动。插件文件夹不可用时什么都不做。
Future<UserApiFileSync> syncUserApiFiles() async {
  final result = UserApiFileSync();
  if (!pluginFoldersReady) return result;
  final byRel = {for (final a in _userApis) if (a['file'] is String) a['file'] as String: a};
  final files = <String, PluginFile>{};
  var stampsChanged = false;
  for (final kind in const [PluginKind.music, PluginKind.audio, PluginKind.platform]) {
    for (final f in await listPluginFiles(kind)) {
      files[f.rel] = f;
    }
  }
  for (final info in [..._userApis]) {
    final rel = info['file'];
    if (rel is! String || files.containsKey(rel) || pendingPluginWrites.contains(rel)) continue;
    _userApis.remove(info);
    result.removed.add(info);
  }
  for (final f in files.values) {
    if (pendingPluginWrites.contains(f.rel)) continue;
    final String stamp;
    try {
      stamp = await _fileStamp(f.file);
    } catch (_) {
      continue;
    }
    final info = byRel[f.rel];
    if (info != null && info['fileStamp'] == stamp) continue;
    final String script;
    try {
      script = (await f.file.readAsString()).replaceFirst('\uFEFF', '');
    } catch (_) {
      continue;
    }
    final hash = pluginTextHash(script);
    if (info != null) {
      info['fileStamp'] = stamp;
      stampsChanged = true;
      if (info['fileHash'] == hash) continue;
      info['fileHash'] = hash;
      try {
        final header = _scriptHeaderInfo(script);
        if (header['name']!.isEmpty) header['name'] = info['name']?.toString() ?? f.stem;
        if (header['type']!.isEmpty) header['type'] = _folderType(f.rel);
        info.addAll(header);
      } catch (_) {}
      result.changed.add(info['id'] as String);
      continue;
    }
    final Map<String, String> header;
    try {
      header = _scriptHeaderInfo(script);
    } catch (e) {
      if (_rejectedUserApiFiles.add('${f.rel}#$hash')) debugPrint('plugin ${f.rel}: missing /* */ header, skipped');
      continue;
    }
    if (header['name']!.isEmpty) header['name'] = f.stem;
    if (header['type']!.isEmpty) header['type'] = _folderType(f.rel);
    final id = 'user_api_f_${pluginTextHash(f.rel).substring(0, 10)}';
    _userApis.add({
      'id': id,
      ...header,
      'allowShowUpdateAlert': true,
      'file': f.rel,
      'fileHash': hash,
      'fileStamp': stamp,
    });
    result.added.add(id);
  }
  if (!result.isEmpty || stampsChanged) await saveData(_userApiPrefix, _userApis);
  return result;
}

String _folderType(String rel) => switch (rel.split('/').first) {
  'audio-source' => 'audio',
  'platform-source' => 'platform',
  _ => '',
};

/// 源 [id] 的脚本正文：优先读插件文件夹，否则读旧版数据库存储；找不到时为空串。
Future<dynamic> getUserApiScript(String id) async {
  final info = _userApis.where((a) => a['id'] == id).firstOrNull;
  final rel = info?['file'];
  if (rel is String && pluginFoldersReady) return (await readPluginFile(rel)) ?? '';
  return (await getData<dynamic>('$_userApiPrefix$id')) ?? '';
}

// 脚本头允许的字段及其最大长度，超长部分截断并加 '...'。
const _infoNames = {
  'name': 24,
  'description': 36,
  'author': 56,
  'homepage': 1024,
  'version': 36,
  // 源种类：`audio` 为音频源、`platform` 为平台源，缺省为音乐源。
  'type': 16,
};

Map<String, String> _matchInfo(String scriptInfo) {
  final infoArr = scriptInfo.split(RegExp(r'\r?\n'));
  final rxp = RegExp(r'^\s?\*\s?@(\w+)\s(.+)$');
  final infos = <String, String>{};
  for (final info in infoArr) {
    final result = rxp.firstMatch(info);
    if (result == null) continue;
    final key = result.group(1)!;
    if (!_infoNames.containsKey(key) && !_userApiPrototypeNames.contains(key)) continue;
    if (key == '__proto__') continue;
    infos[key] = legacyTrim(result.group(2)!);
  }
  for (final e in _infoNames.entries) {
    var v = infos[e.key] ?? '';
    if (v.length > e.value) v = '${v.substring(0, e.value)}...';
    infos[e.key] = v;
  }
  return infos;
}

// 原版 JS 用对象查表判断字段名，Object 原型上的属性名也会通过检查，这里照搬该行为（__proto__ 除外）。
const _userApiPrototypeNames = {'constructor', '__defineGetter__', '__defineSetter__', 'hasOwnProperty', '__lookupGetter__', '__lookupSetter__', 'isPrototypeOf', 'propertyIsEnumerable', 'toString', 'toLocaleString', 'valueOf', '__proto__'};
final _userApiRandom = Random();

// 解析脚本开头的 /* */ 注释头；没有注释头时抛异常（提示添加失败）。
Map<String, String> _scriptHeaderInfo(String script) {
  final result = RegExp(r'^\/\*[\S|\s]+?\*\/').firstMatch(script);
  if (result == null) throw Exception(i18n.t('user_api_add_failed_tip'));
  return _matchInfo(result.group(0)!);
}

/// 添加一个自定义源：解析脚本头、写入插件文件并保存列表；保存失败时回滚已写入的文件。
/// [extra] 合并进源信息，例如源仓库导入时的 repo / repoDir / repoHash。
/// [defaultType] 用于脚本头没有声明 `@type` 的情况（例如从音频源页面导入）。
Future<Map<String, dynamic>> addUserApi(String script, [Map<String, dynamic>? extra, String? defaultType]) async {
  final scriptInfo = _scriptHeaderInfo(script);
  if ((scriptInfo['type'] ?? '').isEmpty && defaultType != null && defaultType != 'music') scriptInfo['type'] = defaultType;
  if (scriptInfo['name']!.isEmpty) {
    scriptInfo['name'] = 'user_api_${dateFormat(DateTime.now())}';
  }
  final randomText = legacyNumberString(_userApiRandom.nextDouble());
  final rnd = randomText.substring(min(2, randomText.length), min(5, randomText.length));
  final apiInfo = <String, dynamic>{
    'id': 'user_api_${rnd}_${DateTime.now().millisecondsSinceEpoch}',
    ...scriptInfo,
    'allowShowUpdateAlert': true,
    ...?extra,
  };
  final rel = newPluginRel(PluginKind.ofSourceType(apiInfo['type']?.toString()), apiInfo['id'] as String, taken: _userApiFiles());
  apiInfo['file'] = rel;
  await whilePluginWriting(rel, () async {
    await writePluginFile(rel, script);
    await _stampUserApiFile(apiInfo, script);
    _userApis.add(apiInfo);
    try {
      await saveData(_userApiPrefix, _userApis);
    } catch (_) {
      _userApis.remove(apiInfo);
      await deletePluginFile(rel);
      rethrow;
    }
  });
  return apiInfo;
}

/// 替换已有源的脚本，并按新脚本头更新名称、版本等信息，id 不变；种类变化时文件移到新文件夹。
/// 源不存在时返回 null。
Future<Map<String, dynamic>?> updateUserApiScript(String id, String script, [Map<String, dynamic>? extra]) async {
  final idx = _userApis.indexWhere((a) => a['id'] == id);
  if (idx < 0) return null;
  final scriptInfo = _scriptHeaderInfo(script);
  final prev = _userApis[idx];
  if (scriptInfo['name']!.isEmpty) scriptInfo['name'] = prev['name']?.toString() ?? '';
  if (scriptInfo['type']!.isEmpty) scriptInfo.remove('type');
  final next = <String, dynamic>{...prev, ...scriptInfo, ...?extra};
  final kind = PluginKind.ofSourceType(next['type']?.toString());
  final oldRel = prev['file'] is String ? prev['file'] as String : null;
  final rel = oldRel != null && oldRel.startsWith('${kind.folder}/')
      ? oldRel
      : newPluginRel(kind, id, taken: _userApiFiles());
  next['file'] = rel;
  await whilePluginWriting(rel, () async {
    await writePluginFile(rel, script);
    await _stampUserApiFile(next, script);
    _userApis[idx] = next;
    try {
      await saveData(_userApiPrefix, _userApis);
    } catch (_) {
      _userApis[idx] = prev;
      rethrow;
    }
  });
  if (oldRel != null && oldRel != rel) await deletePluginFile(oldRel);
  return next;
}

/// 修改源的种类（`audio` 音频源、`platform` 平台源、空串音乐源），脚本文件随之移到对应文件夹。
Future<void> setUserApiType(String id, String type) async {
  final idx = _userApis.indexWhere((a) => a['id'] == id);
  if (idx < 0) return;
  final next = {..._userApis[idx], 'type': type};
  final oldRel = next['file'];
  final kind = PluginKind.ofSourceType(type);
  if (oldRel is String && pluginFoldersReady && !oldRel.startsWith('${kind.folder}/')) {
    final script = await readPluginFile(oldRel);
    if (script != null) {
      final rel = newPluginRel(kind, id, taken: _userApiFiles());
      next['file'] = rel;
      await whilePluginWriting(rel, () async {
        await writePluginFile(rel, script);
        await _stampUserApiFile(next, script);
        _userApis[idx] = next;
        await saveData(_userApiPrefix, _userApis);
      });
      await deletePluginFile(oldRel);
      return;
    }
  }
  _userApis[idx] = next;
  await saveData(_userApiPrefix, _userApis);
}

/// 内存中源列表的副本，不读存储。
List<Map<String, dynamic>> currentUserApiList() => [for (final a in _userApis) {...a}];

const _sourceRepoKey = StorageDataPrefix.sourceRepo;

/// 已添加的源仓库列表。
Future<List<Map<String, dynamic>>> getSourceRepoList() async => asMapList(await getData<dynamic>(_sourceRepoKey));

Future<void> saveSourceRepoList(List<Map<String, dynamic>> list) => saveData(_sourceRepoKey, list);

/// 源仓库引导已完成或被跳过时的标记（值为官方仓库地址）。有标记后不再自动显示引导，
/// 用户删掉官方仓库也不会被重新加回来。
Future<String?> getSourceRepoGuideDone() async => (await getData<dynamic>(StorageDataPrefix.sourceRepoGuideDone))?.toString();

Future<void> saveSourceRepoGuideDone(String url) => saveData(StorageDataPrefix.sourceRepoGuideDone, url);

/// 导入的主题脚本：[{id, script, sourceUrl, addedAt, updatedAt}]。
Future<List<Map<String, dynamic>>> getAppearanceThemes() async =>
    asMapList(await getData<dynamic>(StorageDataPrefix.appearanceThemes));

Future<void> saveAppearanceThemes(List<Map<String, dynamic>> list) =>
    saveData(StorageDataPrefix.appearanceThemes, list);

/// 每个主题脚本的选项取值：{themeId: {key: value}}。
Future<Map<String, dynamic>> getAppearanceOptions() async =>
    asMap(await getData<dynamic>(StorageDataPrefix.appearanceOptions));

Future<void> saveAppearanceOptions(Map<String, dynamic> options) =>
    saveData(StorageDataPrefix.appearanceOptions, options);

/// 主题脚本的 describe 结果与当前生效主题的 render 结果缓存，启动时免跑脚本。
Future<Map<String, dynamic>> getAppearanceCache() async =>
    asMap(await getData<dynamic>(StorageDataPrefix.appearanceCache));

Future<void> saveAppearanceCache(Map<String, dynamic> cache) =>
    saveData(StorageDataPrefix.appearanceCache, cache);

/// 导入的均衡器脚本：[{id, script, sourceUrl, repo, repoDir, addedAt, updatedAt}]。
Future<List<Map<String, dynamic>>> getEqualizerScripts() async =>
    asMapList(await getData<dynamic>(StorageDataPrefix.equalizerScripts));

Future<void> saveEqualizerScripts(List<Map<String, dynamic>> list) =>
    saveData(StorageDataPrefix.equalizerScripts, list);

/// 每个均衡器脚本的选项取值：{scriptId: {key: value}}。
Future<Map<String, dynamic>> getEqualizerOptions() async =>
    asMap(await getData<dynamic>(StorageDataPrefix.equalizerOptions));

Future<void> saveEqualizerOptions(Map<String, dynamic> options) =>
    saveData(StorageDataPrefix.equalizerOptions, options);

/// describe 结果与当前生效的滤波器链缓存，启动时免跑脚本。
Future<Map<String, dynamic>> getEqualizerCache() async =>
    asMap(await getData<dynamic>(StorageDataPrefix.equalizerCache));

Future<void> saveEqualizerCache(Map<String, dynamic> cache) =>
    saveData(StorageDataPrefix.equalizerCache, cache);

/// 删除 [ids] 对应的源及其脚本文件，返回剩余列表。
/// 注意：沿用原版逻辑，会按下标从 [ids] 中移除元素（会修改调用方传入的列表）。
Future<List<Map<String, dynamic>>> removeUserApi(List<String> ids) async {
  final removeKeys = <String>[];
  final removeFiles = <String>[];
  for (var index = _userApis.length - 1; index > -1; index--) {
    if (ids.contains(_userApis[index]['id'])) {
      removeKeys.add('$_userApiPrefix${_userApis[index]['id']}');
      final rel = _userApis[index]['file'];
      if (rel is String) removeFiles.add(rel);
      _userApis.removeAt(index);
      if (index < ids.length) ids.removeAt(index);
    }
  }
  await saveData(_userApiPrefix, _userApis);
  if (removeKeys.isNotEmpty) await removeDataMultiple(removeKeys);
  for (final rel in removeFiles) {
    await deletePluginFile(rel);
  }
  return [..._userApis];
}

/// 设置源 [id] 是否允许弹出更新提醒并保存。
Future<void> setUserApiAllowShowUpdateAlert(String id, bool enable) async {
  final idx = _userApis.indexWhere((a) => legacyJsonEqual(legacyProperty(a, 'id'), id));
  if (idx < 0) return;
  _userApis[idx]['allowShowUpdateAlert'] = enable;
  await saveData(_userApiPrefix, _userApis);
}
