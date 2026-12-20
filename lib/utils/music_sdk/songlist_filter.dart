/// 多条件筛选的歌单分类。
///
/// 支持筛选的歌单源（[SongListApi.multiSelectTagGroups] 不为 null）的标签 id 为 `<组>:<值>`，
/// 例如听友FM 的 `t:11`（类型）、`s:popular`（排序）、`st:1`（状态）。选中的多个标签用 `|`
/// 连成一个分类 id（例如 `t:11|t:46|s:popular`），保存与缓存都按这个字符串处理。
/// 可多选的组里同时选中的标签取并集，其余组同一时刻只选一个。
library;

/// 分类 id 里选中的标签 id。
List<String> filterTagParts(String tagId) => [
      for (final p in tagId.split('|'))
        if (p.contains(':')) p,
    ];

/// 标签 id 所在的组（`t:11` → `t`）。
String filterGroupOf(String chipId) {
  final i = chipId.indexOf(':');
  return i < 0 ? '' : chipId.substring(0, i);
}

/// 组 [group] 里选中的值（`t:11|t:46` → `['11', '46']`）。
List<String> filterValuesOf(String tagId, String group) => [
      for (final p in filterTagParts(tagId))
        if (filterGroupOf(p) == group) p.substring(group.length + 1),
    ];

bool filterTagActive(String tagId, String chipId) => filterTagParts(tagId).contains(chipId);

/// 选中或取消 [chipId]：已选中则取消；[multiGroups] 以外的组先清掉同组的其他标签。
String toggleFilterTag(String tagId, String chipId, Set<String> multiGroups) {
  final parts = filterTagParts(tagId);
  if (parts.remove(chipId)) return parts.join('|');
  final group = filterGroupOf(chipId);
  if (!multiGroups.contains(group)) parts.removeWhere((p) => filterGroupOf(p) == group);
  parts.add(chipId);
  return parts.join('|');
}

/// 分类 id 的显示名称：按标签信息（`{tags: [{list: [{id, name}]}]}`）查名称，用「、」连接。
String filterTagName(Map<String, dynamic>? tagInfo, String tagId, [String fallback = '']) {
  final parts = filterTagParts(tagId);
  if (parts.isEmpty) return fallback;
  final names = <String, String>{};
  final groups = tagInfo?['tags'];
  if (groups is List) {
    for (final g in groups) {
      final list = g is Map ? g['list'] : null;
      if (list is! List) continue;
      for (final t in list) {
        if (t is Map && t['id'] != null) names.putIfAbsent(t['id'].toString(), () => t['name']?.toString() ?? '');
      }
    }
  }
  final labels = [for (final p in parts) if ((names[p] ?? '').isNotEmpty) names[p]!];
  return labels.isEmpty ? fallback : labels.join('、');
}
