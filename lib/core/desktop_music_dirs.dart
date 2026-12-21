import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../plugins/storage.dart';
import '../store/setting/state.dart';
import '../utils/portable_storage.dart' show portableLayout;

/// PC 版（Windows / Linux / macOS）的本地音乐目录：用户添加的音乐文件夹，以及下载目录。
///
/// - 音乐文件夹：保存在存储键 [_foldersKey]；从没设置过时默认是系统的「音乐」文件夹
///   （Linux 按 XDG user-dirs，macOS 为 ~/Music，Windows 为 %USERPROFILE%\Music）。
///   本地音乐（core/local_music.dart）扫描这些文件夹，并监视其中的变化自动重新扫描。
/// - 下载目录：设置 download.dir；空值为默认的「音乐/Muselo」（没有音乐文件夹时退回应用目录）。
///   在线歌曲与网盘歌曲下载到其下的 Online、<网盘账号> 子目录（core/cloud/library.dart 的 songDownloadDir）。

const _foldersKey = '@desktop_music_folders';

List<String>? _folders;

/// 系统的「音乐」文件夹；找不到时返回 null。
String? systemMusicDirectory() {
  final env = Platform.environment;
  String? home = Platform.isWindows ? env['USERPROFILE'] : env['HOME'];
  if (home == null || home.isEmpty) return null;
  if (Platform.isLinux) {
    // XDG user-dirs：中文等本地化系统里「音乐」文件夹不一定叫 Music。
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

/// 用户的音乐文件夹（已去重）；没设置过时为系统「音乐」文件夹。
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

/// 添加音乐文件夹。已在列表里、或在已有文件夹之内时不重复添加，返回 false；
/// 新文件夹包含已有文件夹时，被包含的那些合并掉。
Future<bool> addDesktopMusicFolder(String path) async {
  final folders = await desktopMusicFolders();
  final target = _normalize(path);
  if (folders.any((f) => isSameOrInside(target, _normalize(f)))) return false;
  folders.removeWhere((f) => isSameOrInside(_normalize(f), target));
  folders.add(path);
  await _saveFolders(folders);
  return true;
}

Future<void> removeDesktopMusicFolder(String path) async {
  final folders = await desktopMusicFolders();
  folders.remove(path);
  await _saveFolders(folders);
}

String _normalize(String path) {
  var p = path.replaceAll('\\', '/');
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  return Platform.isWindows || Platform.isMacOS ? p.toLowerCase() : p;
}

/// [path] 与 [dir] 相同或在其之内（已规范化的路径）。
bool isSameOrInside(String path, String dir) => path == dir || path.startsWith(dir.endsWith('/') ? dir : '$dir/');

/// 路径是否在某个音乐文件夹里（含文件夹本身）。
Future<bool> insideDesktopMusicFolders(String path) async {
  final target = _normalize(path);
  return (await desktopMusicFolders()).any((f) => isSameOrInside(target, _normalize(f)));
}

/// 默认下载目录：Windows 绿色版为程序目录下的 Downloads；其余为「音乐/Muselo」，没有音乐文件夹时为应用目录下的 cloud_downloads。
Future<String> defaultDesktopDownloadDirectory() async {
  final portable = portableLayout;
  if (portable != null) return portable.downloads;
  return legacyDesktopDownloadDirectory();
}

/// 非绿色版的默认下载目录。绿色版仍把它算作下载目录之一：之前下载到这里的歌曲照样出现在「下载」里。
Future<String> legacyDesktopDownloadDirectory() async {
  final music = systemMusicDirectory();
  if (music != null) return '$music${Platform.pathSeparator}Muselo';
  return '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}cloud_downloads';
}

/// 当前下载目录（设置 download.dir，空值为默认）。
Future<String> desktopDownloadDirectory() async {
  final custom = settingState.setting['download.dir']?.toString().trim() ?? '';
  return custom.isNotEmpty ? custom : defaultDesktopDownloadDirectory();
}

/// 目录能否写入：建出来并写一个探测文件。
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
