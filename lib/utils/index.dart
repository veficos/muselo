import 'dart:collection';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../config/legacy_values.dart' show legacyTruthy, legacyNumber;
import '../models/types.dart';
import 'legacy_undefined.dart';
import 'legacy_type_error.dart';
import 'legacy_string.dart' show legacyString, legacyJsonEqual;

export 'common.dart';

/// 比较版本号：返回 1（current 较新）、-1（target 较新）或 0。
/// 算法来自 https://stackoverflow.com/a/53387532：非数字字符（如 beta、rc）被转成很小的负数段，
/// 因此预发布版本低于正式版；各段按 JS 的 32 位整数语义比较。
int compareVer(dynamic currentVer, dynamic targetVer) {
  String fix(Match m) => '.${m.group(0)!.toLowerCase().codeUnitAt(0) - 2147483647}.';
  final rxp = RegExp(r'[^0-9.]');
  final a = legacyString(currentVer).replaceAllMapped(rxp, fix).split('.');
  final b = legacyString(targetVer).replaceAllMapped(rxp, fix).split('.');
  int toInt32(String value) {
    final number = legacyNumber(value).toDouble();
    if (!number.isFinite || number == 0) return 0;
    final bits = number.truncateToDouble() % 4294967296.0;
    return (bits >= 2147483648.0 ? bits - 4294967296.0 : bits).toInt();
  }
  final c = a.length > b.length ? a.length : b.length;
  for (var i = 0; i < c; i++) {
    final x = i < a.length ? toInt32(a[i]) : 0;
    final y = i < b.length ? toInt32(b[i]) : 0;
    if (x > y) return 1;
    if (x < y) return -1;
  }
  return 0;
}

/// 把旧版（v1）歌曲结构转为新版 [MusicInfo]：平台相关字段移入 `meta`，旧版 flac32bit 音质改名为 flac24bit。
MusicInfo toNewMusicInfo(Map<String, dynamic> oldMusicInfo) {
  dynamic read(String key) => legacyProperty(oldMusicInfo, key);
  final songmid = read('songmid');
  final source = read('source');
  final meta = <String, dynamic>{
    'songId': songmid,
    'albumName': read('albumName'),
    'picUrl': read('img'),
  };
  final newInfo = <String, dynamic>{
    'id': '${legacyString(source)}_${legacyString(songmid)}',
    'name': read('name'),
    'singer': read('singer'),
    'source': source,
    'interval': read('interval'),
    'meta': meta,
  };
  if (legacyJsonEqual(source, 'local')) {
    final path = read('filePath');
    meta['filePath'] = legacyNullish(path) ? (legacyNullish(songmid) ? '' : songmid) : path;
    final ext = read('ext');
    meta['ext'] = legacyNullish(ext)
        ? RegExp(r'\.(\w+)$').firstMatch(legacyString(meta['filePath']))?.group(1) ?? ''
        : ext;
  } else {
    meta['qualitys'] = read('types');
    meta['_qualitys'] = read('_types');
    meta['albumId'] = read('albumId');
    _convertLegacyQuality(meta);
    switch (source) {
      case 'kg':
        meta['hash'] = read('hash');
        newInfo['id'] = '${legacyString(songmid)}_${legacyString(read('hash'))}';
        break;
      case 'tx':
        meta['strMediaMid'] = read('strMediaMid');
        meta['albumMid'] = read('albumMid');
        meta['id'] = read('songId');
        break;
      case 'mg':
        meta['copyrightId'] = read('copyrightId');
        meta['lrcUrl'] = read('lrcUrl');
        meta['mrcUrl'] = read('mrcUrl');
        meta['trcUrl'] = read('trcUrl');
        break;
      case 'bi':
        meta['aid'] = read('aid');
        break;
    }
  }
  newInfo['meta'] = legacySongObject(meta);
  return legacySongObject(newInfo);
}

/// 把新版 [MusicInfo] 转回旧版歌曲结构（导出旧格式、兼容旧接口时使用）。
Map<String, dynamic> toOldMusicInfo(MusicInfo minfo) {
  final meta = legacyProperty(minfo, 'meta');
  dynamic read(String key) => legacyProperty(meta, key);
  final source = legacyProperty(minfo, 'source');
  final pic = read('picUrl');
  final old = <String, dynamic>{
    'name': legacyProperty(minfo, 'name'),
    'singer': legacyProperty(minfo, 'singer'),
    'source': source,
    'songmid': read('songId'),
    'interval': legacyProperty(minfo, 'interval'),
    'albumName': read('albumName'),
    'img': legacyNullish(pic) ? '' : pic,
    'typeUrl': <String, dynamic>{},
  };
  if (legacyJsonEqual(source, 'local')) {
    old['filePath'] = read('filePath');
    old['ext'] = read('ext');
    old['albumId'] = '';
    old['types'] = <dynamic>[];
    old['_types'] = <String, dynamic>{};
  } else {
    old['albumId'] = read('albumId');
    old['types'] = read('qualitys');
    old['_types'] = read('_qualitys');
    switch (source) {
      case 'kg':
        old['hash'] = read('hash');
        break;
      case 'tx':
        old['strMediaMid'] = read('strMediaMid');
        old['albumMid'] = read('albumMid');
        old['songId'] = read('id');
        break;
      case 'mg':
        old['copyrightId'] = read('copyrightId');
        old['lrcUrl'] = read('lrcUrl');
        old['mrcUrl'] = read('mrcUrl');
        old['trcUrl'] = read('trcUrl');
        break;
      case 'bi':
        old['aid'] = read('aid');
        break;
    }
  }
  return old;
}

/// 音质表是否仍是旧版写法：有 flac32bit 而没有 flac24bit。
bool needsLegacyQualityConversion(Map qualities) =>
    legacyTruthy(qualities['flac32bit']) && !legacyTruthy(qualities['flac24bit']);

void _convertLegacyQuality(dynamic meta) {
  final qualityMap = legacyProperty(meta, '_qualitys');
  final oldQuality = legacyProperty(qualityMap, 'flac32bit');
  if (legacyTruthy(oldQuality) && !legacyTruthy(legacyProperty(qualityMap, 'flac24bit'))) {
    (qualityMap as Map)['flac24bit'] = oldQuality;
    qualityMap.remove('flac32bit');
    meta['qualitys'] = (legacyProperty(meta, 'qualitys') as List).map((quality) {
      if (legacyJsonEqual(legacyProperty(quality, 'type'), 'flac32bit')) {
        quality['type'] = 'flac24bit';
      }
      return quality;
    }).toList();
  }
}

/// 修正 2.0.0-dev.8 之前保存的新版列表数据中的音质（flac32bit → flac24bit）；本地与网盘歌曲原样返回。
MusicInfo fixNewMusicInfoQuality(MusicInfo musicInfo) {
  final source = legacyProperty(musicInfo, 'source');
  if (legacyJsonEqual(source, 'local') || legacyJsonEqual(source, 'cloud')) return musicInfo;
  _convertLegacyQuality(legacyProperty(musicInfo, 'meta'));
  return musicInfo;
}

// 区分「没有 id 字段」与「id 为 null」，对应 JS 里的 undefined 与 null。
class _MissingMusicId extends LegacyUndefined {
  const _MissingMusicId();
}

dynamic _musicId(Map song) =>
    song.containsKey('id') ? song['id'] : const _MissingMusicId();

// 按 JS Set（SameValueZero）语义比较 id 的集合：数字按值比较、NaN 等于 NaN，对象按引用比较。
HashSet<dynamic> _musicIds() => HashSet<dynamic>(
  equals: (a, b) {
    if (a is LegacyUndefined || b is LegacyUndefined) {
      return a is LegacyUndefined && b is LegacyUndefined;
    }
    if (a is num && b is num) {
      return (a.isNaN && b.isNaN) || a.toDouble() == b.toDouble();
    }
    if (a == null || a is String || a is bool) return a == b;
    return identical(a, b);
  },
  hashCode: (value) {
    if (value is LegacyUndefined || value == null) return 0;
    if (value is num) return value.isNaN ? 1 : value.toDouble().hashCode;
    if (value is String || value is bool) return value.hashCode;
    return identityHashCode(value);
  },
);

bool _musicFieldTruthy(dynamic value) =>
    value is! LegacyUndefined && legacyTruthy(value);

/// 过滤歌曲列表：去掉 id 或歌名为假值的项和重复 id 的项，并把缺失的 singer 补为空串（会修改原 Map）。
List<T> filterMusicList<T extends Map<String, dynamic>>(List<T> list) {
  final ids = _musicIds();
  return list.where((s) {
    final id = _musicId(s);
    if (!_musicFieldTruthy(id) || ids.contains(id) || !_musicFieldTruthy(s['name'])) return false;
    if (s['singer'] == null || s['singer'] is LegacyUndefined) s['singer'] = '';
    ids.add(id);
    return true;
  }).toList();
}

/// 按 id 去重，保留首次出现的项。
List<T> deduplicationList<T extends Map<String, dynamic>>(List<T> list) {
  final ids = _musicIds();
  return list.where((s) {
    final id = _musicId(s);
    if (ids.contains(id)) return false;
    ids.add(id);
    return true;
  }).toList();
}

// 歌名里常见的命名实体。平台脚本返回的一般已是纯文本，所以不再内置完整的 HTML 实体表。
const _namedEntityValues = <String, String>{
  '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&apos;': "'", '&nbsp;': '\u00a0',
  '&middot;': '·', '&hellip;': '…', '&mdash;': '—', '&ndash;': '–', '&ldquo;': '“', '&rdquo;': '”',
  '&lsquo;': '‘', '&rsquo;': '’', '&times;': '×', '&copy;': '©', '&reg;': '®', '&trade;': '™',
};
final _namedEntityPattern = RegExp(_namedEntityValues.keys.map(RegExp.escape).join('|'));
String _decodeNamedEntities(String value) {
  if (!value.contains('&')) {
    return value;
  }
  return value.replaceAllMapped(
      _namedEntityPattern, (match) => _namedEntityValues[match.group(0)]!);
}
final _numericEntity = RegExp(r'&#(?:[xX]([0-9a-fA-F]+)|([0-9]+));?');
// HTML 规范对数字实体的修正表：0 与 Windows-1252 控制区（128–159）映射到对应字符。
const _htmlNumericReplacements = <int, int>{
  0: 0xfffd, 128: 0x20ac, 130: 0x201a, 131: 0x0192,
  132: 0x201e, 133: 0x2026, 134: 0x2020, 135: 0x2021,
  136: 0x02c6, 137: 0x2030, 138: 0x0160, 139: 0x2039,
  140: 0x0152, 142: 0x017d, 145: 0x2018, 146: 0x2019,
  147: 0x201c, 148: 0x201d, 149: 0x2022, 150: 0x2013,
  151: 0x2014, 152: 0x02dc, 153: 0x2122, 154: 0x0161,
  155: 0x203a, 156: 0x0153, 158: 0x017e, 159: 0x0178,
};

/// 解码歌名中的 HTML 实体（数字实体与常见命名实体）；非法码位替换为 U+FFFD。
/// 假值返回空串；非字符串抛 [StateError]。
String decodeName([dynamic str = '']) {
  if (!legacyTruthy(str)) return '';
  if (str is! String) throw StateError('HTML text has no replace method');
  final out = StringBuffer();
  var end = 0;
  for (final match in _numericEntity.allMatches(str)) {
    out.write(_decodeNamedEntities(str.substring(end, match.start)));
    final hex = match.group(1);
    final point = int.tryParse(hex ?? match.group(2)!, radix: hex == null ? 10 : 16);
    out.write(String.fromCharCode(
      point == null || point < 0 || point > 0x10ffff ||
              (point >= 0xd800 && point <= 0xdfff)
          ? 0xfffd
          : _htmlNumericReplacements[point] ?? point,
    ));
    end = match.end;
  }
  out.write(_decodeNamedEntities(str.substring(end)));
  return out.toString();
}

Map<String, String>? _stMap;
/// 加载简繁转换表（assets/s2t.json），只加载一次。
Future<void> initS2T() async {
  if (_stMap != null) return;
  final s = await rootBundle.loadString('assets/s2t.json');
  _stMap = (jsonDecode(s) as Map).cast<String, String>();
}

/// 简体转繁体，逐字查表；[initS2T] 尚未完成时原样返回。[source] 可以是字符串或字符列表。
String langS2T(dynamic source) {
  final Iterable<dynamic> characters;
  if (source is String) {
    characters = source.runes.map(String.fromCharCode);
  } else if (source is List) {
    characters = source;
  } else {
    throw LegacyTypeError('iterator method is not callable');
  }
  final result = <dynamic>[];
  for (final character in characters) {
    result.add(_stMap?[legacyString(character)] ?? character);
  }
  return result.map((value) => legacyNullish(value) ? '' : legacyString(value)).join();
}
