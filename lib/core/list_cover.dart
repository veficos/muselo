import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../plugins/storage.dart';
import '../utils/log.dart';

/// 用户为列表自定义的封面：列表 id → 封面文件名（保存在应用支持目录的 list_covers 下）。
/// 只存文件名，iOS 容器路径变化后仍能找到；未设置时列表封面由前四首歌曲的封面拼成（不足四首时用第一首）。
const _storageKey = '@list_cover';

final listCoverRevision = ValueNotifier<int>(0);
Map<String, String> _covers = {};
String _dir = '';
Future<void>? _loading;

Future<void> initListCovers() => _loading ??= _load();

Future<void> _load() async {
  _dir = '${(await getApplicationSupportDirectory()).path}/list_covers';
  final raw = await getData<dynamic>(_storageKey);
  if (raw is Map) _covers = {for (final e in raw.entries) if (e.value is String) '${e.key}': e.value as String};
  listCoverRevision.value++;
}

/// 已设置的自定义封面文件路径；未加载或未设置时返回 null。
String? listCoverPath(dynamic listId) {
  final name = _covers['$listId'];
  if (name == null || _dir.isEmpty) return null;
  return '$_dir/$name';
}

bool hasListCover(dynamic listId) => _covers.containsKey('$listId');

Future<void> _save() async {
  await saveData(_storageKey, _covers);
  listCoverRevision.value++;
}

Future<void> _deleteFile(String? name) async {
  if (name == null) return;
  try {
    await File('$_dir/$name').delete();
  } on FileSystemException {
    // 文件已不存在
  }
}

/// 把 [sourcePath] 复制为列表封面。每次使用新文件名，避免图片缓存显示旧封面。
Future<void> setListCover(dynamic listId, String sourcePath) async {
  await initListCovers();
  final dot = sourcePath.lastIndexOf('.');
  final ext = dot > sourcePath.lastIndexOf('/') ? sourcePath.substring(dot + 1).toLowerCase() : 'jpg';
  final safeId = '$listId'.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  final name = '${safeId}_${DateTime.now().millisecondsSinceEpoch}.$ext';
  await Directory(_dir).create(recursive: true);
  await File(sourcePath).copy('$_dir/$name');
  final old = _covers['$listId'];
  _covers['$listId'] = name;
  await _save();
  await _deleteFile(old);
}

Future<void> clearListCover(dynamic listId) async {
  await initListCovers();
  final old = _covers.remove('$listId');
  if (old == null) return;
  await _save();
  await _deleteFile(old);
}

/// 删除已不存在的列表留下的封面。
Future<void> pruneListCovers(Iterable<dynamic> existingIds) async {
  await initListCovers();
  final keep = {for (final id in existingIds) '$id'};
  final stale = _covers.keys.where((id) => !keep.contains(id)).toList();
  if (stale.isEmpty) return;
  for (final id in stale) {
    await _deleteFile(_covers.remove(id));
  }
  try {
    await _save();
  } catch (error) {
    log.warn('Prune list covers failed: $error');
  }
}
