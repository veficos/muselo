/// 多条件筛选的歌单分类工具。
///
/// 支持筛选的平台（SongListApi.multiSelectTagGroups 非 null）的标签 id 形如 `<组>:<值>`，
/// 例如 `t:11`（类型）、`s:popular`（排序）、`st:1`（状态）。选中的多个标签用 `|` 连成一个分类 id
/// （如 `t:11|t:46|s:popular`），保存与缓存都以这个字符串为单位。
/// 可多选的组内同时选中的标签取并集；其他组同一时刻只能选一个。
library;

/// 分类 id 中选中的标签 id（忽略不含 `:` 的片段）。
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

/// 标签 [chipId] 是否在分类 id 中被选中。
bool filterTagActive(String tagId, String chipId) => filterTagParts(tagId).contains(chipId);

/// 切换 [chipId] 的选中状态并返回新的分类 id：已选中则取消；否则选中，且不在 [multiGroups] 中的组会先清掉同组的其他标签。
String toggleFilterTag(String tagId, String chipId, Set<String> multiGroups) {
  final parts = filterTagParts(tagId);
  if (parts.remove(chipId)) return parts.join('|');
  final group = filterGroupOf(chipId);
  if (!multiGroups.contains(group)) parts.removeWhere((p) => filterGroupOf(p) == group);
  parts.add(chipId);
  return parts.join('|');
}

/// 分类 id 的显示名称：在标签信息（`{tags: [{list: [{id, name}]}]}`）中查各标签名称并用「、」连接；
/// 一个都查不到时返回 [fallback]。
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
