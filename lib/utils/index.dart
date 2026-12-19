import 'dart:collection';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../config/legacy_values.dart' show legacyNumberString, legacyTruthy, legacyNumber;
import '../lang/i18n.dart';
import '../models/types.dart';
import 'common.dart';
import 'legacy_date.dart';
import 'legacy_html_entities.dart';
import 'legacy_undefined.dart';
import 'legacy_type_error.dart';
import 'legacy_string.dart' show legacyString, legacyJsonEqual, legacyJsonNumber;

export 'common.dart';

/// https://stackoverflow.com/a/53387532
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

/// 修复2.0.0-dev.8之前的新列表数据音质
MusicInfo fixNewMusicInfoQuality(MusicInfo musicInfo) {
  final source = legacyProperty(musicInfo, 'source');
  if (legacyJsonEqual(source, 'local') || legacyJsonEqual(source, 'cloud')) return musicInfo;
  _convertLegacyQuality(legacyProperty(musicInfo, 'meta'));
  return musicInfo;
}

class _MissingMusicId extends LegacyUndefined {
  const _MissingMusicId();
}

dynamic _musicId(Map song) =>
    song.containsKey('id') ? song['id'] : const _MissingMusicId();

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

List<T> deduplicationList<T extends Map<String, dynamic>>(List<T> list) {
  final ids = _musicIds();
  return list.where((s) {
    final id = _musicId(s);
    if (ids.contains(id)) return false;
    ids.add(id);
    return true;
  }).toList();
}

/// 时间格式化
String dateFormat2(dynamic time) {
  final differ = ((DateTime.now().millisecondsSinceEpoch.toDouble() - legacyDateNumber(time).toDouble()) / 1000).truncateToDouble();
  if (differ < 60) {
    return i18n.t('date_format_second', {'num': legacyNumberString(differ)});
  } else if (differ < 3600) {
    return i18n.t('date_format_minute', {'num': legacyNumberString((differ / 60).truncateToDouble())});
  } else if (differ < 86400) {
    return i18n.t('date_format_hour', {'num': legacyNumberString((differ / 3600).truncateToDouble())});
  } else {
    return dateFormat(time);
  }
}

/// 格式化播放数量
String formatPlayCount(dynamic value) {
  final number = legacyJsonNumber(value);
  if (number > 100000000) {
    return '${legacyNumberString((number / 10000000).truncateToDouble() / 10)}亿';
  }
  if (number > 10000) {
    return '${legacyNumberString((number / 1000).truncateToDouble() / 10)}万';
  }
  return legacyString(value);
}

const _namedEntityValues = legacyHtmlEntities;
final _namedEntityPattern = RegExp(
  (_namedEntityValues.keys.toList()..sort((a, b) => b.length.compareTo(a.length)))
      .map(RegExp.escape).join('|'),
);
String _decodeNamedEntities(String value) {
  if (!value.contains('&')) {
    return value;
  }
  return value.replaceAllMapped(
      _namedEntityPattern, (match) => _namedEntityValues[match.group(0)]!);
}
final _numericEntity = RegExp(r'&#(?:[xX]([0-9a-fA-F]+)|([0-9]+));?');
const _htmlNumericReplacements = <int, int>{
  0: 0xfffd, 128: 0x20ac, 130: 0x201a, 131: 0x0192,
  132: 0x201e, 133: 0x2026, 134: 0x2020, 135: 0x2021,
  136: 0x02c6, 137: 0x2030, 138: 0x0160, 139: 0x2039,
  140: 0x0152, 142: 0x017d, 145: 0x2018, 146: 0x2019,
  147: 0x201c, 148: 0x201d, 149: 0x2022, 150: 0x2013,
  151: 0x2014, 152: 0x02dc, 153: 0x2122, 154: 0x0161,
  155: 0x203a, 156: 0x0153, 158: 0x017e, 159: 0x0178,
};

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
Future<void> initS2T() async {
  if (_stMap != null) return;
  final s = await rootBundle.loadString('assets/s2t.json');
  _stMap = (jsonDecode(s) as Map).cast<String, String>();
}

/// 简体转繁体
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
