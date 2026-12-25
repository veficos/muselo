import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../plugins/storage.dart';
import '../utils/log.dart';

// 用户为列表自定义的封面：列表 id → 封面文件名，文件放在应用支持目录的 list_covers 下。
// 只存文件名而不存完整路径，因为 iOS 的容器路径会变。未设置时，列表封面由前四首歌的封面拼成
// （不足四首时用第一首）。
const _storageKey = '@list_cover';

/// 自定义封面增删改时递增，界面监听它刷新。
final listCoverRevision = ValueNotifier<int>(0);
Map<String, String> _covers = {};
String _dir = '';
Future<void>? _loading;

/// 加载封面记录，只执行一次，可重复调用。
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

/// 列表是否设置了自定义封面。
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
    // 文件已不存在，忽略
  }
}

/// 把 [sourcePath] 复制为列表封面并删除旧封面。每次都用新文件名，避免图片缓存继续显示旧封面。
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

/// 清除列表的自定义封面并删除文件。
Future<void> clearListCover(dynamic listId) async {
  await initListCovers();
  final old = _covers.remove('$listId');
  if (old == null) return;
  await _save();
  await _deleteFile(old);
}

/// 删除已不存在的列表留下的封面；[existingIds] 为现存全部列表 id。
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
