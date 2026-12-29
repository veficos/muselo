/// 歌曲信息（新格式），对应原 Muselo.Music.MusicInfo：`{id, name, singer, source, interval, meta}` 等字段。
typedef MusicInfo = Map<String, dynamic>;

/// 下载列表项，对应原 Muselo.Download.ListItem。
typedef DownloadListItem = Map<String, dynamic>;

/// 在线平台的来源代码。
const onlineSources = ['kw', 'kg', 'tx', 'wy', 'mg', 'bi', 'ty', 'bs', 'yt', 'qt', 'et'];

/// [MusicInfo] 常用字段的便捷读取。
extension MusicInfoExt on Map<String, dynamic> {
  String get id => this['id']?.toString() ?? '';
  String get name => this['name']?.toString() ?? '';
  String get singer => this['singer']?.toString() ?? '';
  String get source => this['source']?.toString() ?? '';
  String? get interval => this['interval']?.toString();
  /// 歌曲的 meta；不是 `Map<String, dynamic>` 时就地转换（或新建空 map）并写回，返回的 map 可直接修改。
  Map<String, dynamic> get meta {
    final m = this['meta'];
    if (m is Map<String, dynamic>) return m;
    if (m is Map) {
      final mm = Map<String, dynamic>.from(m);
      this['meta'] = mm;
      return mm;
    }
    final mm = <String, dynamic>{};
    this['meta'] = mm;
    return mm;
  }

  bool get isLocal => source == 'local';
}

/// 深拷贝 JSON 兼容数据（Map、List 与标量），Map 的键统一转为字符串。
dynamic jsonClone(dynamic v) {
  if (v is Map) return v.map((k, val) => MapEntry(k.toString(), jsonClone(val)));
  if (v is List) return v.map(jsonClone).toList();
  return v;
}

/// 把任意值转成 `Map<String, dynamic>`；不是 Map 时返回空 map。
Map<String, dynamic> asMap(dynamic v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) return Map<String, dynamic>.from(v);
  return <String, dynamic>{};
}

/// 把列表中的每个元素转成 `Map<String, dynamic>`；不是 List 时返回空列表。
List<Map<String, dynamic>> asMapList(dynamic v) {
  if (v is! List) return [];
  return v.map((e) => asMap(e)).toList();
}
