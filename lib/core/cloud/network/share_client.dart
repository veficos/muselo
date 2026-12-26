import '../models.dart';

/// 网络共享（SMB、NFS、FTP）目录中的一项；[size] 为字节数，目录为 0。
/// [link] 表示该项是已解析为目标类型的符号链接，递归删除时只删链接本身、不进入其目标。
class ShareEntry {
  final String name;
  final bool isDir;
  final int size;
  final bool link;
  const ShareEntry(this.name, {required this.isDir, this.size = 0, this.link = false});
}

/// 一个已连接的网络共享会话。路径一律相对于共享根目录，以 `/` 分隔、不带首尾 `/`，根目录为空串。
///
/// 实现约定：
/// - 连接、认证或协议失败抛 [CloudException]；其文案会展示给用户，不得包含密码；
/// - 用户名或密码错误抛 [CloudAuthExpired]，网络存储账号据此被标记为需要重新登录；
/// - 同一会话上的请求可由实现内部串行化；调用方为每个播放流单独建立会话。
abstract class ShareClient {
  /// 列出目录内容（不含 `.` 与 `..`）。
  Future<List<ShareEntry>> list(String path);

  /// 文件大小；文件不存在或是目录时抛 [CloudException]。
  Future<int> size(String path);

  /// 按块读取 [start, end) 区间的字节；取消订阅时停止读取。
  Stream<List<int>> read(String path, int start, int end);

  /// 改名或移动文件（[dir] 为 true 时是目录）：[from] → [to]，两者都是完整相对路径。[to] 已存在时抛 [CloudException]，不覆盖。
  Future<void> rename(String from, String to, {bool dir = false});

  /// 删除文件。
  Future<void> delete(String path);

  /// 新建目录（父目录须已存在）；同名项已存在时抛 [CloudException]。
  Future<void> mkdir(String path);

  /// 删除空目录；目录非空时由服务器拒绝并抛 [CloudException]。
  Future<void> rmdir(String path);

  /// 断开连接；可重复调用。
  Future<void> close();
}

/// 拼接共享内的相对路径（[dir] 为空表示根目录）。
String joinSharePath(String dir, String name) => dir.isEmpty ? name : '$dir/$name';

/// 规范化用户填写的目录：统一为 `/` 分隔并去掉首尾与重复的 `/`；包含 `.`、`..` 或控制字符时抛 [CloudException]。
String normalizeSharePath(String value) {
  final parts = value.replaceAll('\\', '/').split('/').where((p) => p.isNotEmpty).toList();
  for (final p in parts) {
    if (p == '.' || p == '..' || RegExp(r'[\x00-\x1f]').hasMatch(p)) throw const CloudException('invalid path');
  }
  return parts.join('/');
}
