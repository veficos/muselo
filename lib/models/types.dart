/// Muselo.Music.MusicInfo（新格式）
typedef MusicInfo = Map<String, dynamic>;

/// Muselo.Download.ListItem
typedef DownloadListItem = Map<String, dynamic>;

const onlineSources = ['kw', 'kg', 'tx', 'wy', 'mg', 'bi', 'ty'];

extension MusicInfoExt on Map<String, dynamic> {
  String get id => this['id']?.toString() ?? '';
  String get name => this['name']?.toString() ?? '';
  String get singer => this['singer']?.toString() ?? '';
  String get source => this['source']?.toString() ?? '';
  String? get interval => this['interval']?.toString();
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

/// 深拷贝 JSON 兼容数据
dynamic jsonClone(dynamic v) {
  if (v is Map) return v.map((k, val) => MapEntry(k.toString(), jsonClone(val)));
  if (v is List) return v.map(jsonClone).toList();
  return v;
}

Map<String, dynamic> asMap(dynamic v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) return Map<String, dynamic>.from(v);
  return <String, dynamic>{};
}

List<Map<String, dynamic>> asMapList(dynamic v) {
  if (v is! List) return [];
  return v.map((e) => asMap(e)).toList();
}
