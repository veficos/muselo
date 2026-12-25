import 'package:flutter/foundation.dart';

import '../../models/types.dart';
import '../../utils/data.dart';

// 首页歌单分类的「自定义置顶标签」：按平台保存在歌单设置的 pinnedTags 字段，懒加载、内存缓存。

/// 一个置顶分类标签。
typedef PinnedTag = ({String id, String name});

/// 任一平台的自定义分类加载或变更后自增，界面监听它来刷新。
final pinnedTagsRevision = ValueNotifier<int>(0);

final Map<String, List<PinnedTag>> _data = {};
bool _loaded = false;
Future<void>? _loading;

/// 从持久化设置加载全部平台的自定义分类；只加载一次，并发调用共享同一个 Future。
Future<void> ensurePinnedTagsLoaded() {
  if (_loaded) return Future.value();
  return _loading ??= getSongListSetting().then((setting) {
    final raw = setting['pinnedTags'];
    if (raw is Map) {
      raw.forEach((source, list) {
        if (list is! List) return;
        _data[source.toString()] = [
          for (final t in asMapList(list))
            if ((t['id']?.toString() ?? '').isNotEmpty) (id: t['id'].toString(), name: t['name']?.toString() ?? ''),
        ];
      });
    }
    _loaded = true;
    pinnedTagsRevision.value++;
  });
}

/// [source] 平台的自定义分类（只读副本）；null 表示从未自定义，首页应改用热门标签。
List<PinnedTag>? customTagsOf(String source) => _data[source] == null ? null : List.unmodifiable(_data[source]!);

/// 设置 [source] 平台的首页分类并立即持久化；传 null 恢复为热门标签。
/// 空 id 和重复 id 会被丢弃，保留首次出现的顺序。
void setCustomTags(String source, List<PinnedTag>? list) {
  if (list == null) {
    _data.remove(source);
  } else {
    final seen = <String>{};
    _data[source] = [for (final t in list) if (t.id.isNotEmpty && seen.add(t.id)) t];
  }
  saveSongListSetting({
    'pinnedTags': {
      for (final e in _data.entries) e.key: [for (final t in e.value) {'id': t.id, 'name': t.name}],
    },
  });
  pinnedTagsRevision.value++;
}
