import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha1;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../plugins/storage.dart';
import 'portable_storage.dart';

/// 各类脚本插件的文件夹。脚本正文只存在这些文件夹里（数据库只存名称、来源仓库、选项等元数据），
/// 用户把 .js 文件放进对应文件夹就会被载入，删掉文件即移除。
enum PluginKind {
  music('music-source'),
  audio('audio-source'),
  platform('platform-source'),
  theme('theme-source'),
  equalizer('equalizer-source');

  const PluginKind(this.folder);
  final String folder;

  /// 自定义源种类（userApiKindOf 的取值）对应的文件夹。
  static PluginKind ofSourceType(String? type) => switch (type) {
    'audio' => PluginKind.audio,
    'platform' => PluginKind.platform,
    _ => PluginKind.music,
  };
}

/// 文件夹里的一个脚本文件。
class PluginFile {
  /// 相对插件根目录、以 / 分隔的路径，如 `music-source/foo.js`；也是元数据里记录的 `file`。
  final String rel;
  final File file;
  const PluginFile(this.rel, this.file);

  String get name => rel.substring(rel.lastIndexOf('/') + 1);
  String get stem => name.endsWith('.js') ? name.substring(0, name.length - 3) : name;
}

Directory? _root;

/// 插件根目录（`.../Plugins`）。须先 [initPluginFolders]。
Directory get pluginsRoot {
  final root = _root;
  if (root == null) throw StateError('plugin folders not initialized');
  return root;
}

bool get pluginFoldersReady => _root != null;

const _rootKey = '@plugins_root';

/// 选定插件根目录并建好各类子文件夹：
/// - Windows 绿色版：程序目录\Plugins；Linux：程序所在目录/Plugins（可写时；单文件版为单文件所在目录）；
/// - Android：应用专属外部存储（Android/data/<包名>/files/Plugins，可用文件管理器或 USB 放入）；
/// - iOS：Documents/Plugins（「文件」App 可见）；macOS 及其他情况：应用支持目录/Plugins。
///
/// 根目录换了位置（例如 Linux 程序目录变得不可写）时，把旧目录里的脚本复制过来，免得源全部消失。
Future<void> initPluginFolders({String? root}) async {
  final dir = Directory(root ?? await _chooseRoot());
  await dir.create(recursive: true);
  for (final kind in PluginKind.values) {
    await Directory(_join(dir.path, kind.folder)).create(recursive: true);
  }
  _root = dir;
  if (root != null) return;
  try {
    final prev = (await getData<dynamic>(_rootKey))?.toString();
    if (prev != null && prev.isNotEmpty && prev != dir.path) await _copyMissing(Directory(prev), dir);
    if (prev != dir.path) await saveData(_rootKey, dir.path);
  } catch (e) {
    debugPrint('plugin folders: $e');
  }
}

/// 给用户看的文件夹位置：按文件管理器里的层级拆成几段（用 › 连起来显示），而不是一长串绝对路径。
/// - iOS：[docsDir]（应用的 Documents）在「文件」App 里显示为「我的 iPhone › <应用名>」，首段用 [deviceLabel]；
/// - Android：`/storage/emulated/0` 是「内部存储」，首段用 [storageLabel]；
/// - 其他情况按路径分隔符拆开。
List<String> pluginFolderDisplaySegments(
  String path, {
  required bool ios,
  required bool android,
  String? docsDir,
  String appName = 'Muselo',
  String deviceLabel = 'On My iPhone',
  String storageLabel = 'Internal Storage',
}) {
  List<String> split(String p) => p.split(RegExp(r'[\\/]+')).where((e) => e.isNotEmpty).toList();
  if (ios && docsDir != null && docsDir.isNotEmpty) {
    final base = docsDir.endsWith('/') ? docsDir.substring(0, docsDir.length - 1) : docsDir;
    if (path == base || path.startsWith('$base/')) return [deviceLabel, appName, ...split(path.substring(base.length))];
  }
  if (android) {
    final m = RegExp(r'^/(?:storage/emulated/\d+|sdcard)(?=/|$)').firstMatch(path);
    if (m != null) return [storageLabel, ...split(path.substring(m.end))];
  }
  return split(path);
}

Future<String> _chooseRoot() async {
  final portable = portableLayout;
  if (portable != null) return _pluginsIn(portable.root);
  if (Platform.isLinux) {
    // 单文件版由自解压头启动，程序解在缓存目录里：插件文件夹放在单文件旁边（MUSELO_APP_DIR）。
    final appDir = Platform.environment['MUSELO_APP_DIR'];
    final exeDir = await _pluginsIn(appDir != null && appDir.isNotEmpty ? appDir : File(Platform.resolvedExecutable).parent.path);
    if (await _writable(exeDir)) return exeDir;
  }
  if (Platform.isAndroid) {
    try {
      final ext = await getExternalStorageDirectory();
      if (ext != null) {
        final dir = await _pluginsIn(ext.path);
        if (await _writable(dir)) return dir;
      }
    } catch (_) {}
  }
  if (Platform.isIOS) return _pluginsIn((await getApplicationDocumentsDirectory()).path);
  return _pluginsIn((await getApplicationSupportDirectory()).path);
}

Future<bool> _writable(String path) async {
  try {
    final dir = Directory(path);
    await dir.create(recursive: true);
    final probe = File(_join(path, '.muselo_write_test'));
    await probe.writeAsString('ok', flush: true);
    await probe.delete();
    return true;
  } catch (_) {
    return false;
  }
}

/// 插件根目录名。
const pluginsFolderName = 'Plugins';

/// [parent] 下的插件根目录（`Plugins`）。旧版本用的是小写 `plugins`：存在而 `Plugins` 不存在时改名过去
/// （Windows 不区分大小写，同一个文件夹只改显示的大小写）。
Future<String> _pluginsIn(String parent) async {
  final target = _join(parent, pluginsFolderName);
  try {
    await renameLegacyPluginsFolder(parent);
  } catch (e) {
    debugPrint('plugin folders: rename failed: $e');
  }
  return target;
}

@visibleForTesting
Future<void> renameLegacyPluginsFolder(String parent) async {
  final dir = Directory(parent);
  if (!await dir.exists()) return;
  final names = <String>{};
  await for (final e in dir.list(followLinks: false)) {
    names.add(e.path.substring(e.path.lastIndexOf(RegExp(r'[\\/]')) + 1));
  }
  if (names.contains(pluginsFolderName) || !names.contains('plugins')) return;
  await Directory(_join(parent, 'plugins')).rename(_join(parent, pluginsFolderName));
}

Future<void> _copyMissing(Directory from, Directory to) async {
  if (!await from.exists()) return;
  for (final kind in PluginKind.values) {
    final src = Directory(_join(from.path, kind.folder));
    if (!await src.exists()) continue;
    await for (final e in src.list()) {
      if (e is! File || !e.path.endsWith('.js')) continue;
      final target = File(_join(_join(to.path, kind.folder), e.uri.pathSegments.last));
      if (!await target.exists()) await e.copy(target.path);
    }
  }
}

String _join(String a, String b) => '$a${Platform.pathSeparator}$b';

/// [kind] 文件夹的绝对路径。
String pluginFolderPath(PluginKind kind) => _join(pluginsRoot.path, kind.folder);

File pluginFileOf(String rel) => File(_join(pluginsRoot.path, rel.replaceAll('/', Platform.pathSeparator)));

/// [kind] 文件夹里的全部 .js 文件（不含隐藏文件），按文件名排序。
Future<List<PluginFile>> listPluginFiles(PluginKind kind) async {
  final dir = Directory(pluginFolderPath(kind));
  if (!await dir.exists()) return const [];
  final out = <PluginFile>[];
  await for (final e in dir.list(followLinks: true)) {
    if (e is! File) continue;
    final name = e.uri.pathSegments.last;
    if (name.startsWith('.') || !name.toLowerCase().endsWith('.js')) continue;
    out.add(PluginFile('${kind.folder}/$name', e));
  }
  out.sort((a, b) => a.rel.compareTo(b.rel));
  return out;
}

/// 读出脚本；文件不存在时返回 null。去掉开头的 BOM。
Future<String?> readPluginFile(String rel) async {
  final f = pluginFileOf(rel);
  if (!await f.exists()) return null;
  return (await f.readAsString()).replaceFirst('\uFEFF', '');
}

/// 先写临时文件再改名，避免写到一半时被扫描到。
Future<void> writePluginFile(String rel, String text) async {
  final f = pluginFileOf(rel);
  await f.parent.create(recursive: true);
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString(text, flush: true);
  await tmp.rename(f.path);
}

Future<void> deletePluginFile(String? rel) async {
  if (rel == null || rel.isEmpty) return;
  try {
    final f = pluginFileOf(rel);
    if (await f.exists()) await f.delete();
  } catch (e) {
    debugPrint('plugin folders: delete $rel failed: $e');
  }
}

/// [kind] 文件夹里给 [stem] 起一个不重名的文件名（返回相对路径）；[taken] 为已被记录占用的路径。
String newPluginRel(PluginKind kind, String stem, {Set<String> taken = const {}}) {
  final clean = stem.replaceAll(RegExp(r'[^A-Za-z0-9_.\-\u4e00-\u9fff]'), '_').replaceAll(RegExp(r'^\.+'), '');
  final base = clean.isEmpty ? 'script' : (clean.length > 80 ? clean.substring(0, 80) : clean);
  var rel = '${kind.folder}/$base.js';
  var n = 2;
  while (taken.contains(rel) || pluginFileOf(rel).existsSync()) {
    rel = '${kind.folder}/$base-$n.js';
    n++;
  }
  return rel;
}

String pluginTextHash(String text) => sha1.convert(utf8.encode(text)).toString();

/// 应用自己正在写入的文件：写文件与保存元数据之间，扫描不要把它当成用户新放入的脚本。
final Set<String> pendingPluginWrites = {};

/// 在 [rel] 标记为「应用正在写」期间执行 [body]。
Future<T> whilePluginWriting<T>(String rel, Future<T> Function() body) async {
  pendingPluginWrites.add(rel);
  try {
    return await body();
  } finally {
    pendingPluginWrites.remove(rel);
  }
}

@visibleForTesting
void resetPluginFoldersForTest() => _root = null;
