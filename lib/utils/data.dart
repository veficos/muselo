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
import 'locale_date.dart';
import 'plugin_folders.dart';
import 'legacy_undefined.dart';
import 'legacy_setting_object.dart';
import 'legacy_string.dart' show legacyString, legacyJsonEqual;

const _fontSizeKey = StorageDataPrefix.fontSize;
const _themeKey = StorageDataPrefix.theme;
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
LegacySettingObject? _searchSetting;
Map<String, dynamic>? _songListSetting;
Map<String, dynamic>? _leaderboardSetting;
List<String>? _searchHistoryList;

final _saveListPositionThrottle = throttle(
  (_) => saveData(_listScrollPositionKey, _listPosition),
  1000,
);
final _saveSearchSettingThrottle = throttle(
  (_) => saveData(_searchSettingKey, _searchSetting?.jsonValue),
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

Future<double> getFontSize() async =>
    ((await getData<num>(_fontSizeKey)) ?? 1).toDouble();
Future<void> saveFontSize(double size) => saveData(_fontSizeKey, size);

Future<List<Map<String, dynamic>>> getUserTheme() async =>
    asMapList(await getData<dynamic>(_themeKey));
Future<void> saveUserTheme(List<Map<String, dynamic>> themes) =>
    saveData(_themeKey, themes);

Future<void> _initPosition() async {
  _listPosition ??= asMap(await getData<dynamic>(_listScrollPositionKey));
}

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

Future<void> overwriteListPosition(List<dynamic> ids) async {
  await _initPosition();
  _listPosition!.removeWhere((k, v) => !ids.any((id) => legacySameValueZero(id, k)));
  _saveListPositionThrottle();
}

final _saveListPrevSelectIdThrottle = throttle(
  (_) => saveData(_listPrevSelectIdKey, _listPrevSelectId),
  200,
);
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

Future<void> overwriteListUpdateInfo(List<dynamic> ids) async {
  await _initListUpdateInfo();
  _listUpdateInfo!.removeWhere((k, v) => !ids.any((id) => legacySameValueZero(id, k)));
  _saveListUpdateInfoThrottle();
}

bool _ignoreVersionLoaded = false;
String? _ignoreVersion;
void saveIgnoreVersion(String? version) {
  _ignoreVersion = version;
  _ignoreVersionLoaded = true;
  if (version == null) {
    removeData(_ignoreVersionKey);
  } else {
    saveData(_ignoreVersionKey, version);
  }
}

/// 获取忽略更新的版本号
Future<String?> getIgnoreVersion() async {
  if (!_ignoreVersionLoaded) {
    _ignoreVersion = await getData<String>(_ignoreVersionKey);
    _ignoreVersionLoaded = true;
  }
  return _ignoreVersion;
}

bool _ignoreVersionFailTipTimeLoaded = false;
int? _ignoreVersionFailTipTime;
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

String? _openStoragePath = '';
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

/// 获取上次打开的存储路径
Future<String?> getOpenStoragePath() async {
  if (_openStoragePath == '') {
    _openStoragePath = await getData<String>(_openStoragePathPrefix);
  }
  return _openStoragePath;
}

Future<Map<String, dynamic>> getSearchSetting() async {
  if (_searchSetting == null) {
    final stored = await getData<dynamic>(_searchSettingKey);
    _searchSetting = LegacySettingObject(stored ?? DefaultSetting.search);
  }
  return _searchSetting!.spread();
}

Future<void> saveSearchSetting(Map<String, dynamic> setting) async {
  if (_searchSetting == null) await getSearchSetting();
  var requiredSave = false;
  if (legacyTruthy(setting['source']) &&
      !legacyJsonEqual(_searchSetting!.read('source'), setting['source'])) {
    requiredSave = true;
  }
  if (legacyTruthy(setting['type']) &&
      !legacyJsonEqual(_searchSetting!.read('type'), setting['type'])) {
    requiredSave = true;
  }
  if (legacyTruthy(setting['temp_source']) &&
      !legacyJsonEqual(
        _searchSetting!.read('temp_source'),
        setting['temp_source'],
      )) {
    requiredSave = true;
  }
  if (!requiredSave) return;
  _searchSetting = _searchSetting!.assign(setting);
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

Future<Map<String, dynamic>> getSongListSetting() async {
  if (_songListSetting == null) {
    final d = await getData<dynamic>(_songListSettingKey);
    _songListSetting = d is Map ? asMap(d) : DefaultSetting.songList;
  }
  return {..._songListSetting!};
}

Future<void> saveSongListSetting(Map<String, dynamic> setting) async {
  if (_songListSetting == null) await getSongListSetting();
  _songListSetting!.addAll(setting);
  _saveSongListSettingThrottle();
}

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

Future<Map<String, dynamic>> getViewPrevState() async {
  final d = await getData<dynamic>(_viewPrevStateKey);
  return d is Map ? asMap(d) : DefaultSetting.viewPrevState;
}

void saveViewPrevState(Map<String, dynamic> state) =>
    _saveViewPrevStateThrottle([state]);

final _idFixRxp = RegExp(r'\.0$');

/// 获取用户列表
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

/// 保存用户列表
Future<void> saveUserList(List<Map<String, dynamic>> listInfo) =>
    saveData(_userListKey, listInfo);

/// 获取列表内歌曲
Future<List<Map<String, dynamic>>> getListMusics(dynamic listId) async =>
    asMapList(await getData<dynamic>(_listPrefix + legacyString(listId)));

/// 保存列表内歌曲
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

/// 移除歌曲列表
Future<void> removeListMusics(List<dynamic> ids) async {
  if (ids.length > 1) {
    await removeDataMultiple(ids.map((id) => _listPrefix + legacyString(id)).toList());
  } else if (ids.isNotEmpty) {
    await removeData(_listPrefix + legacyString(ids[0]));
  }
}

const qualitys = ['128k', '320k', 'flac', 'flac24bit'];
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

Future<void> clearMusicUrlByMusic(MusicInfo musicInfo) => removeDataMultiple(
  qualitys
      .map(
        (q) =>
            '${StorageDataPrefix.musicUrl}${legacyString(legacyProperty(musicInfo, 'id'))}_$q',
      )
      .toList(),
);

Future<dynamic> getMusicUrl(MusicInfo musicInfo, String type) async =>
    (await getData<dynamic>(
      '${StorageDataPrefix.musicUrl}${legacyString(legacyProperty(musicInfo, 'id'))}_$type',
    )) ??
    '';
Future<void> saveMusicUrl(
  MusicInfo musicInfo,
  String type,
  dynamic url,
) => saveData(
  '${StorageDataPrefix.musicUrl}${legacyString(legacyProperty(musicInfo, 'id'))}_$type',
  url,
);
Future<void> clearMusicUrl([List<String>? keys]) async {
  keys ??= (await getAllKeys())
      .where((k) => k.startsWith(StorageDataPrefix.musicUrl))
      .toList();
  await removeDataMultiple(keys);
}

Future<void> saveLyric(
  MusicInfo musicInfo,
  Map<String, dynamic> lyricInfo,
) => saveData(
  '${StorageDataPrefix.lyric}${legacyString(legacyProperty(musicInfo, 'id'))}',
  lyricInfo,
);
Future<void> clearLyric([List<String>? keys]) async {
  keys ??= (await getAllKeys())
      .where((k) => k.startsWith(StorageDataPrefix.lyric))
      .toList();
  await removeDataMultiple(keys);
}

/// 返回 Muselo.Player.LyricInfo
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

Future<void> clearOtherSource([List<String>? keys]) async {
  keys ??= (await getAllKeys())
      .where((k) => k.startsWith(StorageDataPrefix.musicOtherSource))
      .toList();
  await removeDataMultiple(keys);
}

/// 获取不喜欢列表信息
Future<String> getDislikeListRules() async =>
    (await getData<String>(_dislikeListPrefix)) ?? '';

/// 保存不喜欢列表信息
Future<void> saveDislikeListRules(String rules) =>
    saveData(_dislikeListPrefix, rules);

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

Future<void> savePlayInfo(Map<String, dynamic> playInfo) =>
    saveData(_playInfoStorageKey, playInfo);

/// 获取上次关闭时的当前歌曲播放信息
Future<dynamic> getPlayInfo() async {
  return getData<dynamic>(_playInfoStorageKey);
}


Future<dynamic> getSyncAuthKey(String serverId) async {
  final keys = await getData<dynamic>(_syncAuthKeyPrefix);
  if (!legacyTruthy(keys)) return null;
  final value = legacyProperty(keys, serverId);
  return legacyNullish(value) ? null : value;
}

Future<void> setSyncAuthKey(String serverId, dynamic info) async {
  final raw = await getData<dynamic>(_syncAuthKeyPrefix);
  final keys = LegacySettingObject(legacyNullish(raw) ? <String, dynamic>{} : raw);
  keys.setProperty(serverId, info);
  await saveData(_syncAuthKeyPrefix, keys.jsonValue);
}

dynamic _syncHostInfo = legacyUndefined;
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

/// 源列表（元数据）。脚本正文存在插件文件夹 `Plugins/<种类>-source/*.js`，记录里的 `file` 为相对路径。
/// 首次运行把旧版存在数据库里的脚本搬进文件夹；随后与文件夹同步（新放入的脚本、被删除或改过的文件）。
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
      // 旧版本保存的源没有种类：读脚本头补上 `type`（音频源脚本标有 `@type audio`）。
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

/// 文件夹同步的结果。
class UserApiFileSync {
  /// 用户新放入文件夹的源 id。
  final added = <String>[];
  /// 文件被修改、脚本需要重新加载的源 id。
  final changed = <String>[];
  /// 文件被删除而移除的源记录。
  final removed = <Map<String, dynamic>>[];
  bool get isEmpty => added.isEmpty && changed.isEmpty && removed.isEmpty;
}

/// 头部无效、已经提示过的文件（路径+内容），避免每次扫描都写日志。
final _rejectedUserApiFiles = <String>{};

/// 让源列表与音乐源、音频源、平台源文件夹一致：新放入的 .js 加为源（文件夹决定缺省种类，脚本头 `@type` 优先），
/// 删除的文件移除对应的源，改过的文件按新脚本头更新名称等信息。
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

/// 源 [id] 的脚本正文（读自插件文件夹）；找不到时为空串。
Future<dynamic> getUserApiScript(String id) async {
  final info = _userApis.where((a) => a['id'] == id).firstOrNull;
  final rel = info?['file'];
  if (rel is String && pluginFoldersReady) return (await readPluginFile(rel)) ?? '';
  return (await getData<dynamic>('$_userApiPrefix$id')) ?? '';
}

const _infoNames = {
  'name': 24,
  'description': 36,
  'author': 56,
  'homepage': 1024,
  'version': 36,
  // 源种类：`audio` 为音频源（Bilibili、听友FM 等），缺省为音乐源。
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

const _userApiPrototypeNames = {'constructor', '__defineGetter__', '__defineSetter__', 'hasOwnProperty', '__lookupGetter__', '__lookupSetter__', 'isPrototypeOf', 'propertyIsEnumerable', 'toString', 'toLocaleString', 'valueOf', '__proto__'};
final _userApiRandom = Random();

Map<String, String> _scriptHeaderInfo(String script) {
  final result = RegExp(r'^\/\*[\S|\s]+?\*\/').firstMatch(script);
  if (result == null) throw Exception(i18n.t('user_api_add_failed_tip'));
  return _matchInfo(result.group(0)!);
}

/// [extra] 合并进源信息，例如音乐仓库导入时的 repo / repoDir / repoHash。
/// [defaultType] 用于脚本头没有声明 `@type` 的情况（例如从音频源页面导入）。
Future<Map<String, dynamic>> addUserApi(String script, [Map<String, dynamic>? extra, String? defaultType]) async {
  final scriptInfo = _scriptHeaderInfo(script);
  if ((scriptInfo['type'] ?? '').isEmpty && defaultType != null && defaultType != 'music') scriptInfo['type'] = defaultType;
  if (scriptInfo['name']!.isEmpty) {
    scriptInfo['name'] = 'user_api_${localeDateString(DateTime.now())}';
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

/// 替换已有源的脚本并按新脚本头更新名称、版本等信息，id 不变。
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

/// 修改源的种类（`audio` 为音频源，空串为音乐源），脚本文件随之移到对应文件夹。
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

/// 当前内存中的源列表副本（无需再读存储）。
List<Map<String, dynamic>> currentUserApiList() => [for (final a in _userApis) {...a}];

const _musicRepoKey = StorageDataPrefix.musicRepo;

Future<List<Map<String, dynamic>>> getMusicRepoList() async => asMapList(await getData<dynamic>(_musicRepoKey));

Future<void> saveMusicRepoList(List<Map<String, dynamic>> list) => saveData(_musicRepoKey, list);

/// 已经订阅过的默认仓库地址；用户之后删掉也不会再自动加回来。
Future<String?> getMusicRepoDefaultApplied() async => (await getData<dynamic>(StorageDataPrefix.musicRepoDefault))?.toString();

Future<void> saveMusicRepoDefaultApplied(String url) => saveData(StorageDataPrefix.musicRepoDefault, url);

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

/// 订阅的均衡器仓库（记录格式同音乐仓库）。
Future<List<Map<String, dynamic>>> getEqualizerRepos() async =>
    asMapList(await getData<dynamic>(StorageDataPrefix.equalizerRepos));

Future<void> saveEqualizerRepos(List<Map<String, dynamic>> list) =>
    saveData(StorageDataPrefix.equalizerRepos, list);

/// describe 结果与当前生效的滤波器链缓存，启动时免跑脚本。
Future<Map<String, dynamic>> getEqualizerCache() async =>
    asMap(await getData<dynamic>(StorageDataPrefix.equalizerCache));

Future<void> saveEqualizerCache(Map<String, dynamic> cache) =>
    saveData(StorageDataPrefix.equalizerCache, cache);

/// 已经自动订阅过的官方均衡器仓库地址；用户之后删掉也不会再自动加回来。
Future<String?> getEqualizerDefaultRepoApplied() async =>
    (await getData<dynamic>(StorageDataPrefix.equalizerDefaultRepo))?.toString();

Future<void> saveEqualizerDefaultRepoApplied(String url) => saveData(StorageDataPrefix.equalizerDefaultRepo, url);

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

Future<void> setUserApiAllowShowUpdateAlert(String id, bool enable) async {
  final idx = _userApis.indexWhere((a) => legacyJsonEqual(legacyProperty(a, 'id'), id));
  if (idx < 0) return;
  _userApis[idx]['allowShowUpdateAlert'] = enable;
  await saveData(_userApiPrefix, _userApis);
}
