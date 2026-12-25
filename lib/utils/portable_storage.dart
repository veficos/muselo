import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

/// Windows 绿色版：所有数据都放在程序（muselo.exe）所在目录下，不再写 %APPDATA% / 文档 / %TEMP%。
///
///   <程序目录>\UserData    数据库（设置、列表、主题 / 音乐源 / 均衡器脚本）、窗口位置、歌单封面、主题图片
///   <程序目录>\Cache       歌曲缓存（Songs）、图片缓存与临时文件（Temp）、日志
///   <程序目录>\Downloads   默认的歌曲下载目录
///
/// 实现方式是在启动时替换 path_provider 的平台实现，于是应用和第三方包（图片缓存等）取到的应用支持 / 文档 /
/// 临时 / 缓存目录都落在上面这几个文件夹里。程序目录不可写（例如放在 Program Files 下）时不启用，仍用系统目录。
/// 第一次以绿色版启动时，把旧版 %APPDATA%\com.muselo\Muselo 里的数据复制过来。
class PortableLayout {
  final String root;
  const PortableLayout(this.root);

  String get userData => _join(root, 'UserData');
  String get cache => _join(root, 'Cache');
  String get temp => _join(cache, 'Temp');
  String get songCache => _join(cache, 'Songs');
  String get downloads => _join(root, 'Downloads');
}

String _join(String a, String b) => '$a${Platform.pathSeparator}$b';

/// 当前生效的绿色版目录；非 Windows 或未启用时为 null。
PortableLayout? portableLayout;

/// 启用绿色版目录（仅 Windows 且程序目录可写时）。必须在任何文件读写之前调用（main 中绑定初始化之后）。
/// [force] 与 [programDir] 只供测试在其他平台上模拟。
Future<void> initPortableStorage({@visibleForTesting bool force = false, @visibleForTesting String? programDir}) async {
  if (!Platform.isWindows && !force) return;
  final layout = PortableLayout(programDir ?? File(Platform.resolvedExecutable).parent.path);
  if (!await _writable(layout.userData)) return;
  final system = PathProviderPlatform.instance;
  try {
    await _migrateFromSystem(system, layout);
  } catch (_) {
    // 迁移失败不影响启动：绿色版从空数据开始，旧数据保留在原处。
  }
  for (final dir in [layout.cache, layout.temp]) {
    await Directory(dir).create(recursive: true);
  }
  PathProviderPlatform.instance = _PortablePathProvider(layout, system);
  portableLayout = layout;
}

Future<bool> _writable(String path) async {
  try {
    final dir = await Directory(path).create(recursive: true);
    final probe = File(_join(dir.path, '.muselo_probe'));
    await probe.writeAsBytes(const []);
    await probe.delete();
    return true;
  } on FileSystemException {
    return false;
  }
}

// UserData 里还没有数据库而系统目录里有时，复制旧数据（不删除原文件）。
// 歌曲缓存、图片缓存索引与网盘下载不复制：缓存会重新生成，已下载的歌曲按原绝对路径仍可播放。
Future<void> _migrateFromSystem(PathProviderPlatform system, PortableLayout layout) async {
  if (await File(_join(layout.userData, 'AsyncStorage')).exists()) return;
  final support = await system.getApplicationSupportPath();
  if (support == null || !await File(_join(support, 'AsyncStorage')).exists()) return;
  await _copyDir(Directory(support), Directory(layout.userData),
      skip: (name) => name == 'cloud_downloads' || name.startsWith('libCachedImageData'));
  // 旧版 Windows 把主题图片放在「文档」下。
  final documents = await system.getApplicationDocumentsPath();
  if (documents != null) {
    final images = Directory(_join(documents, 'theme_images'));
    if (await images.exists()) await _copyDir(images, Directory(_join(layout.userData, 'theme_images')));
  }
}

// 递归复制目录，目标已存在的文件不覆盖。
Future<void> _copyDir(Directory from, Directory to, {bool Function(String name)? skip}) async {
  await to.create(recursive: true);
  await for (final entry in from.list(followLinks: false)) {
    final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    if (skip?.call(name) ?? false) continue;
    final target = _join(to.path, name);
    if (entry is Directory) {
      await _copyDir(entry, Directory(target));
    } else if (entry is File && !await File(target).exists()) {
      await entry.copy(target);
    }
  }
}

// 应用支持 / 文档 / 临时 / 缓存目录改指向绿色版目录，其余目录仍交给系统实现。
class _PortablePathProvider extends PathProviderPlatform {
  final PortableLayout layout;
  final PathProviderPlatform system;
  _PortablePathProvider(this.layout, this.system);

  @override
  Future<String?> getTemporaryPath() async => layout.temp;

  @override
  Future<String?> getApplicationSupportPath() async => layout.userData;

  @override
  Future<String?> getApplicationDocumentsPath() async => layout.userData;

  @override
  Future<String?> getApplicationCachePath() async => layout.cache;

  @override
  Future<String?> getLibraryPath() => system.getLibraryPath();

  @override
  Future<String?> getDownloadsPath() => system.getDownloadsPath();

  @override
  Future<String?> getExternalStoragePath() => system.getExternalStoragePath();

  @override
  Future<List<String>?> getExternalCachePaths() => system.getExternalCachePaths();

  @override
  Future<List<String>?> getExternalStoragePaths({StorageDirectory? type}) => system.getExternalStoragePaths(type: type);
}
