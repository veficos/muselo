import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../plugins/storage.dart';
import '../store/setting/state.dart';
import '../utils/portable_storage.dart' show portableLayout;

// PC 版（Windows / Linux / macOS）的本地音乐目录：用户添加的音乐文件夹，以及下载目录。
//
// - 音乐文件夹：存在存储键 `@desktop_music_folders`；从未设置过时默认为系统「音乐」文件夹
//   （Linux 按 XDG user-dirs，macOS 为 ~/Music，Windows 为 %USERPROFILE%\Music）。
//   本地音乐（core/local_music.dart）扫描这些文件夹，并监视变化自动重新扫描。
// - 下载目录：设置项 download.dir，空值表示默认的「音乐/Muselo」（没有音乐文件夹时退回应用目录）。
//   在线歌曲与网盘歌曲分别下载到其下的 Online、<网盘账号> 子目录（见 core/cloud/library.dart 的 songDownloadDir）。

const _foldersKey = '@desktop_music_folders';

/// 音乐文件夹的内存缓存，首次读取后不再访问存储。
List<String>? _folders;

/// 系统「音乐」文件夹的路径，不存在时返回 null。
String? systemMusicDirectory() {
  final env = Platform.environment;
  String? home = Platform.isWindows ? env['USERPROFILE'] : env['HOME'];
  if (home == null || home.isEmpty) return null;
  if (Platform.isLinux) {
    // 按 XDG user-dirs 查找：中文等本地化系统里的「音乐」文件夹不一定叫 Music
    try {
      final config = env['XDG_CONFIG_HOME']?.isNotEmpty == true ? env['XDG_CONFIG_HOME']! : '$home/.config';
      final file = File('$config/user-dirs.dirs');
      if (file.existsSync()) {
        final match = RegExp(r'^XDG_MUSIC_DIR="(.*)"', multiLine: true).firstMatch(file.readAsStringSync());
        if (match != null) {
          final dir = match[1]!.replaceFirst(r'$HOME', home);
          if (dir != home && Directory(dir).existsSync()) return dir;
        }
      }
    } catch (_) {}
  }
  final dir = Platform.isWindows ? '$home\\Music' : '$home/Music';
  return Directory(dir).existsSync() ? dir : null;
}

/// 用户的音乐文件夹列表（返回副本，可随意修改）；从未设置过时为系统「音乐」文件夹。
Future<List<String>> desktopMusicFolders() async {
  if (_folders != null) return List.of(_folders!);
  final raw = await getData<dynamic>(_foldersKey);
  if (raw is List) {
    _folders = [for (final p in raw) if (p is String && p.isNotEmpty) p];
  } else {
    final music = systemMusicDirectory();
    _folders = [?music];
  }
  return List.of(_folders!);
}

Future<void> _saveFolders(List<String> folders) async {
  _folders = folders;
  await saveData(_foldersKey, folders);
}

/// 添加音乐文件夹。已在列表中或位于已有文件夹之内时不添加，返回 false；
/// 新文件夹包含已有文件夹时，把被包含的那些移除（合并成一个）。
Future<bool> addDesktopMusicFolder(String path) async {
  final folders = await desktopMusicFolders();
  final target = _normalize(path);
  if (folders.any((f) => isSameOrInside(target, _normalize(f)))) return false;
  folders.removeWhere((f) => isSameOrInside(_normalize(f), target));
  folders.add(path);
  await _saveFolders(folders);
  return true;
}

/// 移除音乐文件夹（按原样路径匹配）。
Future<void> removeDesktopMusicFolder(String path) async {
  final folders = await desktopMusicFolders();
  folders.remove(path);
  await _saveFolders(folders);
}

/// 统一分隔符为 `/`、去掉末尾 `/`；Windows 与 macOS 文件系统默认不区分大小写，转小写比较。
String _normalize(String path) {
  var p = path.replaceAll('\\', '/');
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  return Platform.isWindows || Platform.isMacOS ? p.toLowerCase() : p;
}

/// [path] 是否与 [dir] 相同或位于其内。两者都应是已规范化的路径。
bool isSameOrInside(String path, String dir) => path == dir || path.startsWith(dir.endsWith('/') ? dir : '$dir/');

/// [path] 是否位于某个音乐文件夹内（含文件夹本身）。
Future<bool> insideDesktopMusicFolders(String path) async {
  final target = _normalize(path);
  return (await desktopMusicFolders()).any((f) => isSameOrInside(target, _normalize(f)));
}

/// 默认下载目录：绿色版（portable）为程序目录下的 Downloads；其它情况见 [legacyDesktopDownloadDirectory]。
Future<String> defaultDesktopDownloadDirectory() async {
  final portable = portableLayout;
  if (portable != null) return portable.downloads;
  return legacyDesktopDownloadDirectory();
}

/// 非绿色版的默认下载目录：「音乐/Muselo」，没有音乐文件夹时为应用支持目录下的 cloud_downloads。
///
/// 绿色版也会把它算作下载目录之一，这样之前下载到这里的歌曲仍会出现在「下载」里。
Future<String> legacyDesktopDownloadDirectory() async {
  final music = systemMusicDirectory();
  if (music != null) return '$music${Platform.pathSeparator}Muselo';
  return '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}cloud_downloads';
}

/// 当前生效的下载目录：设置项 download.dir，空值时为 [defaultDesktopDownloadDirectory]。
Future<String> desktopDownloadDirectory() async {
  final custom = settingState.setting['download.dir']?.toString().trim() ?? '';
  return custom.isNotEmpty ? custom : defaultDesktopDownloadDirectory();
}

/// 检查目录是否可写：创建目录并写入、删除一个探测文件。
Future<bool> canWriteDirectory(String path) async {
  try {
    final dir = Directory(path);
    await dir.create(recursive: true);
    final probe = File('${dir.path}${Platform.pathSeparator}.muselo_probe');
    await probe.writeAsBytes(const []);
    await probe.delete();
    return true;
  } on FileSystemException {
    return false;
  }
}
