import '../models.dart';

/// 网络共享（SMB、NFS、FTP）中的一项。
class ShareEntry {
  final String name;
  final bool isDir;
  final int size;
  const ShareEntry(this.name, {required this.isDir, this.size = 0});
}

/// 一个已连接的网络共享会话。路径一律相对于共享根目录，以 `/` 分隔、不带首尾 `/`，根目录为空串。
///
/// 实现约定：
/// - 连接、认证或协议失败抛 [CloudException]（文案给用户看，不得包含密码）；
/// - 用户名或密码错误抛 [CloudAuthExpired]，网络存储账号据此标记为需要重新登录；
/// - 同一会话上的请求可以由实现内部串行化；调用方为每个播放流单独建立会话。
abstract class ShareClient {
  /// 列出目录（不含 `.` 与 `..`）。
  Future<List<ShareEntry>> list(String path);

  /// 文件大小；文件不存在或是目录时抛 [CloudException]。
  Future<int> size(String path);

  /// 读取 [start, end) 区间的字节，按块产出。取消订阅时停止读取。
  Stream<List<int>> read(String path, int start, int end);

  /// 断开连接；可重复调用。
  Future<void> close();
}

/// 拼接共享内的相对路径。
String joinSharePath(String dir, String name) => dir.isEmpty ? name : '$dir/$name';

/// 规范化用户填写的目录：去掉首尾 `/`，拒绝 `.`、`..` 与控制字符。
String normalizeSharePath(String value) {
  final parts = value.replaceAll('\\', '/').split('/').where((p) => p.isNotEmpty).toList();
  for (final p in parts) {
    if (p == '.' || p == '..' || RegExp(r'[\x00-\x1f]').hasMatch(p)) throw const CloudException('invalid path');
  }
  return parts.join('/');
}
