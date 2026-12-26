import 'dart:async';
import 'package:flutter/foundation.dart' show mergeSort;
import '../../../../../config/legacy_values.dart';

import '../../../../../core/online_download.dart' show onlineSongBaseName;
import '../../../../../models/types.dart';
import '../../../../../utils/common.dart';
import '../../../../../utils/native_modules/locale.dart';

/// 排序用的文件名：本地歌曲取文件名，网盘歌曲取网盘里的文件名；
/// 在线歌曲没有文件，按「下载文件名」设置生成的名字排序（与下载后的文件名一致）。
String songSortFileName(MusicInfo m) {
  final path = m.meta['filePath']?.toString() ?? '';
  if (path.isNotEmpty) return path.split(RegExp(r'[\\/]')).last;
  final cloud = m.meta['cloud'];
  if (cloud is Map && (cloud['name']?.toString() ?? '').isNotEmpty) return cloud['name'].toString();
  return onlineSongBaseName(m);
}

// 把「mm:ss」或「hh:mm:ss」形式的时长换算为秒。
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

/// 排序歌曲。[sortType] 取 up / down / random；[fieldName] 取 name / singer / album / file / time / source（随机时忽略）。
///
/// 原地修改 [list] 并返回它。按时长排序同步完成，没有时长的歌排在升序最前、降序最后；
/// 按文本字段排序需按 [localeId] 做本地化比较，异步返回。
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
        final order = sortOrder(
          list
              .map(
                (m) => switch (fieldName) {
                  'album' => m.meta['albumName']?.toString(),
                  'file' => songSortFileName(m),
                  _ => m[fieldName]?.toString(),
                },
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

        return order.then(apply);
      }
      break;
  }
  return list;
}

// 判重时剔除的括号内容与空白/标点。
final _variantRxp = RegExp(r'(\(|（).+(\)|）)');
final _variantRxp2 = RegExp(
  r'''\s|'|\.|,|，|&|"|、|\(|\)|（|）|`|~|-|<|>|\||/|\]|\[''',
);

/// 重复歌曲条目：[group] 为判重用的规范化歌名，同组的条目视为重复。
class DuplicateMusicItem {
  final String id;
  final String group;
  final MusicInfo musicInfo;
  DuplicateMusicItem(this.id, this.group, this.musicInfo);
}

/// 找出列表中的重复歌曲，按组（规范化后的歌名）相邻排列返回；组按名称排序，只包含出现两次及以上的组。
///
/// [isFilterVariant] 为 true 时忽略括号内容（如「(Live)」）与空白、标点后再比较；
/// 若这样处理后为空，则只去掉空白。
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
  final order = await sortOrder(names);
  return order.expand((index) => listMap[names[index]]!).toList();
}
