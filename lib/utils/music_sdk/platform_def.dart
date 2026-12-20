/// 平台源脚本声明的一个平台：可用接口、元信息（歌单排序、多选分组、歌手每页数、详情页地址）与调用入口。
class PlatformDef {
  /// 平台 id（kw、kg、tx、wy、mg、bi、ty）。
  final String source;

  /// 提供它的平台源脚本 id。
  final String scriptId;

  /// 脚本实现的接口（`search.music`、`songList.list` 等，见 muselo-source 的 PLATFORM_SOURCE.md）。
  final Set<String> actions;

  /// 脚本初始化时声明的其余信息：name、songList、singer、detailUrl。
  final Map<String, dynamic> meta;

  /// 调用脚本接口，返回脚本给出的数据。
  final Future<dynamic> Function(String action, Map<String, dynamic> info) call;

  const PlatformDef({required this.source, required this.scriptId, required this.actions, required this.meta, required this.call});

  bool has(String action) => actions.contains(action);
}
