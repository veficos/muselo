import 'dart:convert';

import 'package:path_provider/path_provider.dart' show getApplicationSupportDirectory;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, sqfliteFfiInit;

import '../utils/platform_features.dart' show isDesktopPlatform;

import '../utils/log.dart';
import '../utils/legacy_json.dart';
import 'storage_error.dart';

// 键值存储，沿用原 RN AsyncStorage 的 SQLite 库（表 `Storage`）和数据格式，旧数据可直接读取。
//
// 值以 JSON 文本保存。超过 [limit] 个字符的值拆成多段存放：主键里存 [partKeyArrPrefix] + 分段 key 的 JSON 数组；
// 旧版本写入的 [partKeyPrefix] + 逗号分隔 key 的格式仍可读取和删除。

/// 旧版分段格式的前缀（分段 key 以 [keySplit] 连接），只读不写。
const partKeyPrefix = '@___PART___';

/// 当前分段格式的前缀，后接分段 key 的 JSON 数组。
const partKeyArrPrefix = '@___PART_A___';
const keySplit = ',';

/// 单个存储值的最大字符数，超过则分段保存。
const limit = 500000;

Database? _db;
Future<Database>? _opening;

// 打开数据库，并发调用共享同一次打开；失败后允许下次重试。
Future<Database> _getDb() async {
  if (_db != null) return _db!;
  _opening ??= () async {
    // 桌面端没有原生 sqflite，改用 FFI 实现。数据库放在应用支持目录：Linux 为 ~/.local/share/<id>，
    // Windows 绿色版为程序目录下的 UserData（见 utils/portable_storage.dart）。
    final String path;
    if (isDesktopPlatform) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      path = '${(await getApplicationSupportDirectory()).path}/AsyncStorage';
    } else {
      path = '${await getDatabasesPath()}/AsyncStorage';
    }
    final db = await openDatabase(
      path,
      version: 2,
      onConfigure: (db) async {},
      onCreate: (db, v) async {
        await db.execute('CREATE TABLE IF NOT EXISTS `Storage` (`key` TEXT NOT NULL, `value` TEXT, PRIMARY KEY(`key`))');
        await db.execute('CREATE TABLE IF NOT EXISTS room_master_table (id INTEGER PRIMARY KEY,identity_hash TEXT)');
      },
      onOpen: (db) async {
        await db.execute('CREATE TABLE IF NOT EXISTS `Storage` (`key` TEXT NOT NULL, `value` TEXT, PRIMARY KEY(`key`))');
      },
    );
    _db = db;
    return db;
  }();
  final opening = _opening!;
  try {
    return await opening;
  } catch (_) {
    if (identical(_opening, opening)) _opening = null;
    rethrow;
  }
}

Future<String?> _getItem(String key) => legacyStorageOperation(() async {
  final db = await _getDb();
  final rows = await db.query('Storage', columns: ['value'], where: '`key` = ?', whereArgs: [key]);
  if (rows.isEmpty) return null;
  return rows.first['value'] as String?;
});

// 每 500 个 key 查一次，避免超出 SQLite 的参数个数上限；结果按 keys 顺序返回，缺失的值为 null。
Future<List<MapEntry<String, String?>>> _multiGet(List<String> keys) => legacyStorageOperation(() async {
  final db = await _getDb();
  final result = <String, String?>{};
  for (var i = 0; i < keys.length; i += 500) {
    final part = keys.sublist(i, (i + 500).clamp(0, keys.length));
    final rows = await db.query('Storage', where: '`key` IN (${List.filled(part.length, '?').join(',')})', whereArgs: part);
    for (final r in rows) {
      result[r['key'] as String] = r['value'] as String?;
    }
  }
  return keys.map((k) => MapEntry(k, result[k])).toList();
});

Future<void> _multiSet(List<MapEntry<String, String>> datas) => legacyStorageOperation(() async {
  final db = await _getDb();
  await db.transaction((txn) async {
    final batch = txn.batch();
    for (final d in datas) {
      batch.insert('Storage', {'key': d.key, 'value': d.value}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  });
}, errorArray: true);

Future<void> _multiRemove(List<String> keys, {bool errorArray = true}) => legacyStorageOperation(() async {
  if (keys.isEmpty) return;
  final db = await _getDb();
  await db.transaction((txn) async {
    for (var i = 0; i < keys.length; i += 500) {
      final part = keys.sublist(i, (i + 500).clamp(0, keys.length));
      await txn.delete('Storage', where: '`key` IN (${List.filled(part.length, '?').join(',')})', whereArgs: part);
    }
  });
}, errorArray: errorArray);

// 把 key/value 编码成待写入的行追加到 datas，超长时拆成分段行加一条索引行。
void _buildData(String key, dynamic value, List<MapEntry<String, String>> datas) {
  final valueStr = legacyJsonEncode(value);
  if (valueStr.length <= limit) {
    datas.add(MapEntry(key, valueStr));
    return;
  }
  final partKeys = <String>[];
  for (var i = 0, len = valueStr.length ~/ limit; i <= len; i++) {
    final partKey = '$partKeyArrPrefix$key$i';
    partKeys.add(partKey);
    final end = ((i + 1) * limit).clamp(0, valueStr.length);
    datas.add(MapEntry(partKey, valueStr.substring(i * limit, end)));
  }
  datas.add(MapEntry(key, partKeyArrPrefix + jsonEncode(partKeys)));
}

Future<dynamic> _handleGetDataOld(String partKeys) async {
  final keys = partKeys.replaceFirst(partKeyPrefix, '').split(keySplit);
  final datas = await _multiGet(keys);
  return legacyJsonDecode(datas.map((d) => d.value ?? '').join(''));
}

Future<dynamic> _handleGetData(String partKeys) async {
  if (partKeys.startsWith(partKeyPrefix)) return _handleGetDataOld(partKeys);
  final keys = (legacyJsonDecode(partKeys.replaceFirst(partKeyArrPrefix, '')) as List).cast<String>();
  final datas = await _multiGet(keys);
  return legacyJsonDecode(datas.map((d) => d.value ?? '').join(''));
}

bool _isPart(String? v) => v != null && (v.startsWith(partKeyPrefix) || v.startsWith(partKeyArrPrefix));

/// 以 JSON 保存 [value]。先删除旧值（含旧分段）再写入，避免残留分段。
Future<void> saveData(String key, dynamic value) async {
  final datas = <MapEntry<String, String>>[];
  _buildData(key, value, datas);
  try {
    await removeData(key);
    await _multiSet(datas);
  } catch (e) {
    log.error('storage error[saveData]:', key, e.toString());
    rethrow;
  }
}

/// 读取并解码 [key] 的值，自动拼接分段；不存在时返回 null。
Future<T?> getData<T>(String key) async {
  String? value;
  try {
    value = await _getItem(key);
  } catch (e) {
    log.error('storage error[getData]:', key, e.toString());
    rethrow;
  }
  if (value == null) return null;
  dynamic result;
  if (_isPart(value)) {
    result = await _handleGetData(value);
  } else {
    result = legacyJsonDecode(value);
  }
  return result as T?;
}

/// 删除 [key] 及其全部分段。
Future<void> removeData(String key) async {
  String? value;
  try {
    value = await _getItem(key);
  } catch (e) {
    log.error('storage error[removeData]:', key, e.toString());
    rethrow;
  }
  final keys = <String>[key];
  if (value != null) {
    if (value.startsWith(partKeyPrefix)) {
      keys.addAll(value.replaceFirst(partKeyPrefix, '').split(keySplit));
    } else if (value.startsWith(partKeyArrPrefix)) {
      keys.addAll((legacyJsonDecode(value.replaceFirst(partKeyArrPrefix, '')) as List).cast<String>());
    }
  }
  try {
    await _multiRemove(keys, errorArray: value != null && _isPart(value));
  } catch (e) {
    log.error('storage error[removeData]:', key, e.toString());
    rethrow;
  }
}

Future<List<String>> getAllKeys() => legacyStorageOperation(() async {
  final db = await _getDb();
  final rows = await db.query('Storage', columns: ['key']);
  return rows.map((r) => r['key'] as String).toList();
});

/// 批量读取，按 [keys] 顺序返回解码后的值（不存在为 null）。
Future<List<MapEntry<String, dynamic>>> getDataMultiple(List<String> keys) async {
  final datas = await _multiGet(keys);
  final result = <MapEntry<String, dynamic>>[];
  for (final d in datas) {
    final value = d.value;
    if (_isPart(value)) {
      result.add(MapEntry(d.key, await _handleGetData(value!)));
    } else {
      result.add(MapEntry(d.key, value == null ? null : legacyJsonDecode(value)));
    }
  }
  return result;
}

/// 批量保存，语义同 [saveData]。
Future<void> saveDataMultiple(List<MapEntry<String, dynamic>> datas) async {
  final allData = <MapEntry<String, String>>[];
  for (final d in datas) {
    _buildData(d.key, d.value, allData);
  }
  try {
    await removeDataMultiple(datas.map((d) => d.key).toList());
    await _multiSet(allData);
  } catch (e) {
    log.error('storage error[saveDataMultiple]:', e.toString());
    rethrow;
  }
}

/// 批量删除，连同各自的分段。
Future<void> removeDataMultiple(List<String> keys) async {
  if (keys.isEmpty) return;
  final datas = await _multiGet(keys);
  final allKeys = <String>[];
  for (final d in datas) {
    allKeys.add(d.key);
    final value = d.value;
    if (value != null) {
      if (value.startsWith(partKeyPrefix)) {
        allKeys.addAll(value.replaceFirst(partKeyPrefix, '').split(keySplit));
      } else if (value.startsWith(partKeyArrPrefix)) {
        allKeys.addAll((legacyJsonDecode(value.replaceFirst(partKeyArrPrefix, '')) as List).cast<String>());
      }
    }
  }
  try {
    await _multiRemove(allKeys);
  } catch (e) {
    log.error('storage error[removeDataMultiple]:', e.toString());
    rethrow;
  }
}

