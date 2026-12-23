import 'dart:async';
import 'package:flutter/foundation.dart' show mergeSort;
import '../../../../../utils/native_locale_sort.dart';
import '../../../../../config/legacy_values.dart';

import '../../../../../models/types.dart';
import '../../../../../utils/common.dart';
import '../../../../../utils/native_modules/locale.dart';

num _getIntv(MusicInfo musicInfo) {
  final interval = musicInfo.interval;
  if (interval == null || interval.isEmpty) return 0;
  final arr = interval.split(':');
  var intv = 0.0;
  var unit = 1.0;
  while (arr.isNotEmpty) {
    intv += legacyParseInt(arr.removeLast()) * unit;
    unit *= 60;
  }
  return intv;
}

/// 排序歌曲  sortType: up|down|random  fieldName: name|singer|album|time|source
FutureOr<List<MusicInfo>> sortListMusicInfo(
  List<MusicInfo> list,
  String sortType,
  String? fieldName,
  String localeId,
) {
  switch (sortType) {
    case 'random':
      arrShuffle(list);
      break;
    case 'up':
    case 'down':
      final down = sortType == 'down';
      if (fieldName == 'time') {
        mergeSort(list, compare: (a, b) {
          if (a.interval == null)
            return b.interval == null ? 0 : (down ? 1 : -1);
          if (b.interval == null) return down ? -1 : 1;
          final d = down ? _getIntv(b) - _getIntv(a) : _getIntv(a) - _getIntv(b);
          return d < 0 ? -1 : (d > 0 ? 1 : 0);
        });
      } else if (fieldName != null) {
        final order = immediateSortOrder(
          list
              .map(
                (m) => fieldName == 'album'
                    ? m.meta['albumName']?.toString()
                    : m[fieldName]?.toString(),
              )
              .toList(),
          locale: localeId,
          descending: down,
        );
        List<MusicInfo> apply(List<int> order) {
          final sorted = order.map((index) => list[index]).toList();
          list.setAll(0, sorted);
          return list;
        }

        if (order is Future<List<int>>) return order.then(apply);
        return apply(order);
      }
      break;
  }
  return list;
}

final _variantRxp = RegExp(r'(\(|（).+(\)|）)');
final _variantRxp2 = RegExp(
  r'''\s|'|\.|,|，|&|"|、|\(|\)|（|）|`|~|-|<|>|\||/|\]|\[''',
);

class DuplicateMusicItem {
  final String id;
  final String group;
  final MusicInfo musicInfo;
  DuplicateMusicItem(this.id, this.group, this.musicInfo);
}

/// 过滤列表内重复的歌曲
Future<List<DuplicateMusicItem>> filterDuplicateMusic(
  List<MusicInfo> list, [
  bool isFilterVariant = true,
]) async {
  final lowerNames = [for (final music in list) music.name.toLowerCase()];
  final listMap = <String, List<DuplicateMusicItem>>{};
  final duplicateList = <String>{};
  void handleFilter(String name, MusicInfo musicInfo) {
    final item = DuplicateMusicItem(musicInfo.id, name, musicInfo);
    if (listMap.containsKey(name)) {
      listMap[name]!.add(item);
      duplicateList.add(name);
    } else {
      listMap[name] = [item];
    }
  }

  for (var index = 0; index < list.length; index++) {
    final m = list[index];
    if (isFilterVariant) {
      var name = lowerNames[index]
          .replaceAll(_variantRxp, '')
          .replaceAll(_variantRxp2, '');
      if (name.isEmpty) name = lowerNames[index].replaceAll(RegExp(r'\s+'), '');
      handleFilter(name, m);
    } else {
      handleFilter(legacyTrim(lowerNames[index]), m);
    }
  }
  final names = duplicateList.toList();
  final order = await sortOrder(names, preserveCodeUnits: true);
  return order.expand((index) => listMap[names[index]]!).toList();
}
