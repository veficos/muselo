import 'package:flutter/foundation.dart';

import '../../models/types.dart';
import '../../utils/data.dart';

typedef PinnedTag = ({String id, String name});

/// 任何平台的自定义分类变化时自增，供界面监听。
final pinnedTagsRevision = ValueNotifier<int>(0);

final Map<String, List<PinnedTag>> _data = {};
bool _loaded = false;
Future<void>? _loading;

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

/// 该平台的自定义分类；null 表示从未自定义（首页用热门标签）。
List<PinnedTag>? customTagsOf(String source) => _data[source] == null ? null : List.unmodifiable(_data[source]!);

/// 设置该平台的首页分类；传 null 恢复为热门标签。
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
