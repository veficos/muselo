import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../../models/types.dart';
import '../../plugins/storage.dart';
import '../../store/list/state.dart';
import '../../store/setting/state.dart';
import '../../utils/common.dart' show formatPlayTime2;
import '../../utils/fs.dart' show externalStorageDirectoryPath;
import '../../utils/log.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../desktop_music_dirs.dart' show canWriteDirectory, desktopDownloadDirectory;
import '../list.dart';
import '../local_folder_lists.dart' show isLocalAudioFile;
import 'accounts.dart';
import 'models.dart';
import 'relay.dart';

// 网盘与应用其他部分的衔接：网盘文件 → 歌曲信息、文件夹导入为歌单、下载到本机、歌单备份与本地歌曲上传。

/// 网盘歌曲的 source 值。
const cloudSource = 'cloud';

/// 由网盘文件夹生成的歌单的 source 值；其 sourceListId 为 `<账号 id>\n<文件夹 id>`。
const cloudFolderListSource = 'cloud_folder';

/// 歌单备份在网盘中的文件夹名与文件名（文件夹位于网盘根目录）。
const cloudBackupFolder = 'Muselo';
const cloudBackupFile = 'muselo_list.muselomc';

/// 已下载网盘文件的记录：`<账号 id>\n<文件 id>` → 本地路径。
const _downloadsKey = '@cloud_downloads';

/// 是否可作为歌曲播放：媒体服务器的曲目，或扩展名为音频格式的文件。
bool isCloudAudioFile(CloudFile f) => !f.isDir && (f.track != null || isLocalAudioFile(f.name));

/// 按「下载文件名」设置的顺序拆分「歌名 - 歌手」形式的文件名（设置以「歌手」开头时视为「歌手 - 歌名」）；
/// 不含分隔符时整个作为歌名。
(String name, String singer) parseSongFileName(String base) {
  final idx = base.indexOf(' - ');
  if (idx <= 0) return (base.trim(), '');
  final a = base.substring(0, idx).trim(), b = base.substring(idx + 3).trim();
  final format = settingState.setting['download.fileName']?.toString() ?? '歌名 - 歌手';
  return format.startsWith('歌手') ? (b, a) : (a, b);
}

String _shortHash(String s) => md5.convert(utf8.encode(s)).toString().substring(0, 16);

/// 把网盘文件转换成歌曲信息。媒体服务器曲目使用其元数据，普通文件从文件名解析歌名与歌手。
///
/// 歌曲 id 由账号 id 与文件 id 的哈希构成，因此同一文件在不同歌单中是同一首歌。[lrcFileId] 为同名歌词文件。
MusicInfo cloudMusicInfo(CloudAccount account, CloudFile file, {String? lrcFileId}) {
  final track = file.track;
  final (name, singer) = track != null ? (track.title, track.artist) : parseSongFileName(file.baseName);
  final cover = track?.coverId;
  lrcFileId ??= track?.lyricsId;
  return {
    'id': 'cloud_${account.id}_${_shortHash(file.id)}',
    'name': name,
    'singer': singer,
    'source': cloudSource,
    'interval': track != null && track.duration > 0 ? formatPlayTime2(track.duration) : null,
    'meta': {
      'songId': file.id,
      'albumName': track?.album ?? '',
      // 媒体服务器的封面经本机中转读取，地址中不含令牌，可以随歌单保存。
      'picUrl': cover == null ? '' : CloudRelay.instance.coverUrl(account.id, cover),
      'ext': file.ext,
      'cloud': {
        'account': account.id,
        // 网盘侧用户 id：其他设备上同一账号的 id 不同时（早期版本登录的账号）据此找回账号。
        if (account.userId.isNotEmpty) 'user': account.userId,
        'file': file.id,
        'name': file.name,
        'size': file.size,
        'lrc': ?lrcFileId,
      },
    },
  };
}

/// 读取歌曲的网盘信息 `{account, file, name, size, lrc?}`；不是网盘歌曲时返回 null。
Map<String, dynamic>? cloudMetaOf(MusicInfo musicInfo) {
  final c = musicInfo.meta['cloud'];
  if (c is! Map || c['account'] is! String || c['file'] is! String) return null;
  return Map<String, dynamic>.from(c);
}

// ---------------------------------------------------------------- 文件夹 → 歌单

/// 文件夹导入结果：是否新建了歌单、增删的歌曲数与文件夹中的歌曲总数。
class CloudImportResult {
  bool created = false;
  int added = 0;
  int removed = 0;
  int total = 0;
}

/// 文件夹中的歌曲，并为每首歌匹配同名（不区分大小写）的 .lrc 歌词。
List<MusicInfo> cloudFolderSongs(CloudAccount account, List<CloudFile> files) {
  final lrc = <String, String>{
    for (final f in files)
      if (!f.isDir && f.ext == 'lrc') f.baseName.toLowerCase(): f.id,
  };
  final songs = files.where(isCloudAudioFile).toList();
  // 媒体服务器已按曲目号或歌单顺序排好；普通网盘按文件名排序。
  if (!songs.any((f) => f.track != null)) songs.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return [for (final f in songs) cloudMusicInfo(account, f, lrcFileId: lrc[f.baseName.toLowerCase()])];
}

/// 文件夹对应歌单的 sourceListId。
String cloudFolderListId(CloudAccount account, String folderId) => '${account.id}\n$folderId';

/// 查找由该文件夹导入的歌单；未导入过时返回 null。
Map<String, dynamic>? cloudFolderList(CloudAccount account, String folderId) {
  final key = cloudFolderListId(account, folderId);
  for (final l in listState.userList) {
    if (l['source'] != cloudFolderListSource) continue;
    final id = l['sourceListId'];
    if (id == key) return l;
    // 在其他设备上导入的歌单：账号 id 不同，但指向本机的同一账号与同一文件夹。
    if (id is! String) continue;
    final sep = id.indexOf('\n');
    if (sep > 0 && id.substring(sep + 1) == folderId && cloudAccountById(id.substring(0, sep), fileId: folderId)?.id == account.id) return l;
  }
  return null;
}

/// 把网盘文件夹导入为歌单；已导入过时改为同步：加入新歌曲、移除文件夹中已不存在的歌曲。
Future<CloudImportResult> importCloudFolder(CloudAccount account, String folderId, String name, List<CloudFile> files) async {
  final result = CloudImportResult();
  final songs = cloudFolderSongs(account, files);
  result.total = songs.length;
  final existing = cloudFolderList(account, folderId);
  if (existing == null) {
    var id = 'userlist_${DateTime.now().millisecondsSinceEpoch}';
    while (listState.userList.any((l) => l['id'] == id)) {
      id = '${id}_';
    }
    await createList(name: name, id: id, list: songs, source: cloudFolderListSource, sourceListId: cloudFolderListId(account, folderId));
    result.created = true;
    result.added = songs.length;
    return result;
  }
  final listId = existing['id'];
  final musics = await getListMusics(listId);
  final wanted = {for (final s in songs) s['id']};
  final have = <dynamic>{};
  final removeIds = <dynamic>[];
  for (final m in musics) {
    final c = cloudMetaOf(m);
      // 只管理属于该账号的网盘歌曲，用户手动加入的其他歌曲保持不变。
    if (c == null || c['account'] != account.id) continue;
    have.add(m['id']);
    if (!wanted.contains(m['id'])) removeIds.add(m['id']);
  }
  final add = songs.where((s) => !have.contains(s['id'])).toList();
  setFetchingListStatus(listId, true);
  try {
    if (removeIds.isNotEmpty) await removeListMusics(listId, removeIds);
    if (add.isNotEmpty) await addListMusics(listId, add, settingState.setting['list.addMusicLocationType']);
  } finally {
    setFetchingListStatus(listId, false);
  }
  result.added = add.length;
  result.removed = removeIds.length;
  return result;
}

// ---------------------------------------------------------------- 下载

/// [_downloadsKey] 记录的内存缓存，首次使用时载入。
Map<String, String>? _downloads;

Future<Map<String, String>> _loadDownloads() async {
  if (_downloads != null) return _downloads!;
  final raw = await getData<dynamic>(_downloadsKey);
  return _downloads = {
    if (raw is Map)
      for (final e in raw.entries)
        if (e.value is String) '${e.key}': e.value as String,
  };
}

String _downloadKey(String accountId, String fileId) => '$accountId\n$fileId';

/// 已下载到本机的文件路径；未下载或文件已被删除时返回 null（并清除失效记录）。
Future<String?> cloudDownloadedPath(String accountId, String fileId) async {
  final map = await _loadDownloads();
  final path = map[_downloadKey(accountId, fileId)];
  if (path == null) return null;
  if (await File(path).exists()) return path;
  map.remove(_downloadKey(accountId, fileId));
  unawaited(saveData(_downloadsKey, map));
  return null;
}

/// 网盘文件改名或移动后 id 变了：把下载记录从旧 id 挪到新 id，已下载的本地文件继续可用。
Future<void> retargetCloudDownload(String accountId, String oldFileId, String newFileId) async {
  if (oldFileId == newFileId) return;
  final map = await _loadDownloads();
  final path = map.remove(_downloadKey(accountId, oldFileId));
  if (path == null) return;
  map[_downloadKey(accountId, newFileId)] = path;
  await saveData(_downloadsKey, map);
}

/// 本机文件改名后，把指向旧路径的下载记录改指新路径。
Future<void> retargetCloudDownloadPath(String oldPath, String newPath) async {
  final map = await _loadDownloads();
  var changed = false;
  for (final e in map.entries.toList()) {
    if (e.value == oldPath) {
      map[e.key] = newPath;
      changed = true;
    }
  }
  if (changed) await saveData(_downloadsKey, map);
}

/// 歌曲下载目录「Muselo/<子目录>」，子目录名中的非法字符会替换为下划线：
///
/// * PC：设置的下载目录下（默认「音乐/Muselo」），不可写时退回应用目录；
/// * Android：外部存储「Music/Muselo」下，没有写权限时退回应用目录；
/// * iOS：应用目录。
///
/// 网盘歌曲按账号名分子目录，在线歌曲放在 Online 下。
Future<Directory> songDownloadDir(String folder) async {
  final safe = folder.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  if (isDesktopPlatform) {
    // PC：使用设置中的下载目录，写不进去时继续往下退回应用目录。
    final base = await desktopDownloadDirectory();
    final dir = Directory('$base${Platform.pathSeparator}${safe.isEmpty ? 'Cloud' : safe}');
    if (await canWriteDirectory(dir.path)) return dir;
  }
  if (Platform.isAndroid) {
    final dir = Directory('$externalStorageDirectoryPath/Music/Muselo/${safe.isEmpty ? 'Cloud' : safe}');
    final existed = await dir.exists();
    try {
      await dir.create(recursive: true);
      final probe = File('${dir.path}/.muselo_probe');
      await probe.writeAsBytes(const []);
      await probe.delete();
      return dir;
    } on FileSystemException {
      // 没有存储权限：清理刚建出来的空目录（目录非空时删除会失败，此时停止即可）。
      if (!existed) {
        for (final d in [dir, dir.parent]) {
          try {
            await d.delete();
          } on FileSystemException {
            break;
          }
        }
      }
    }
  }
  final dir = Directory('${(await getApplicationSupportDirectory()).path}/cloud_downloads/${safe.isEmpty ? 'Cloud' : safe}');
  await dir.create(recursive: true);
  return dir;
}

/// 正在进行的下载：同一文件同时只下载一次，后来的调用共用同一个 Future。
final Map<String, Future<String>> _downloading = {};

/// 取消下载的信号。调用 [cancel] 后正在进行的下载中止并删除临时文件，抛 [CloudDownloadCanceled]。
class CloudDownloadCancel {
  final _done = Completer<void>();
  bool get isCanceled => _done.isCompleted;
  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }

  Future<void> get whenCanceled => _done.future;
}

/// 下载被取消时抛出的异常。
class CloudDownloadCanceled extends CloudException {
  const CloudDownloadCanceled() : super('canceled');
}

/// 网盘歌曲在下载记录中的标识（账号 + 文件）；非网盘歌曲返回 null。
String? cloudDownloadKeyOf(MusicInfo musicInfo) {
  final c = cloudMetaOf(musicInfo);
  return c == null ? null : _downloadKey(c['account'] as String, c['file'] as String);
}

/// 下载网盘歌曲（及同名歌词）到本机并记录，返回本地路径；之后播放优先使用本地文件。已下载时直接返回路径。
/// 同一文件同时只下载一次；下载列表见 [CloudDownloads]（core/cloud/downloads.dart）。
Future<String> downloadCloudSong(MusicInfo musicInfo, {void Function(int received, int total)? onProgress, CloudDownloadCancel? cancel}) {
  final c = cloudMetaOf(musicInfo);
  if (c == null) return Future.error(const CloudException('not a cloud song'));
  final key = _downloadKey(c['account'] as String, c['file'] as String);
  // whenComplete 的回调不能返回被移除的 Future：whenComplete 会等待它，也就是等待自身，永远不会完成。
  return _downloading[key] ??= _download(c, onProgress, cancel).whenComplete(() {
    _downloading.remove(key);
  });
}

Future<String> _download(Map<String, dynamic> c, void Function(int, int)? onProgress, CloudDownloadCancel? cancel) async {
  final accountId = c['account'] as String, fileId = c['file'] as String;
  final done = await cloudDownloadedPath(accountId, fileId);
  if (done != null) return done;
  await initCloudAccounts();
  final account = cloudAccountOfSong(c);
  if (account == null) throw const CloudException('account not found');
  final drive = cloudDriveFor(account);
  if (drive == null) throw const CloudException('unknown drive');
  final dir = await songDownloadDir(account.name);
  final name = '${c['name']}'.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  final target = File('${dir.path}/$name');
  final link = await drive.link(fileId);
  if (cancel?.isCanceled ?? false) throw const CloudDownloadCanceled();
  await fetchSongToFile(link.url, link.headers, target, fallbackTotal: intOfSize(c['size']), onProgress: onProgress, cancel: cancel);
  final lrc = c['lrc'];
  if (lrc is String) {
    try {
      final bytes = await drive.readSmall(lrc);
      final dot = target.path.lastIndexOf('.');
      await File('${dot > 0 ? target.path.substring(0, dot) : target.path}.lrc').writeAsBytes(bytes);
    } catch (e) {
      // 歌词下载失败不影响歌曲本身。
      log.warn('[网盘] 下载歌词失败：$e');
    }
  }
  final map = await _loadDownloads();
  map[_downloadKey(accountId, fileId)] = target.path;
  await saveData(_downloadsKey, map);
  return target.path;
}

/// 把 [url] 下载到 [target]：先写入同名 .part 文件，完成后改名；失败或取消时删除 .part。
/// 响应没有 Content-Length 时以 [fallbackTotal] 作为进度总数。取消时强制断开连接并抛 [CloudDownloadCanceled]。
/// 返回写入的字节数。
Future<int> fetchSongToFile(
  String url,
  Map<String, String> headers,
  File target, {
  int fallbackTotal = 0,
  void Function(int received, int total)? onProgress,
  CloudDownloadCancel? cancel,
}) async {
  final part = File('${target.path}.part');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  // 取消时强制断开连接，让正在等待的读取立即出错。
  unawaited(cancel?.whenCanceled.then((_) => client.close(force: true)));
  var received = 0;
  try {
    final req = await client.getUrl(Uri.parse(url));
    headers.forEach((k, v) => req.headers.set(k, v, preserveHeaderCase: true));
    final res = await req.close();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      await res.drain<void>();
      throw CloudException('HTTP ${res.statusCode}');
    }
    final total = res.contentLength > 0 ? res.contentLength : fallbackTotal;
    final sink = part.openWrite();
    try {
      await for (final chunk in res) {
        if (cancel?.isCanceled ?? false) throw const CloudDownloadCanceled();
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (await target.exists()) await target.delete();
    await part.rename(target.path);
  } catch (e) {
    try {
      if (await part.exists()) await part.delete();
    } catch (_) {}
    if (cancel?.isCanceled ?? false) throw const CloudDownloadCanceled();
    rethrow;
  } finally {
    client.close();
  }
  return received;
}

/// 宽松读取文件大小字段，无法解析时为 0。
int intOfSize(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

// ---------------------------------------------------------------- 歌单备份与上传

/// 上传歌单备份到网盘的「Muselo」文件夹，覆盖旧备份。
Future<void> uploadCloudBackup(CloudAccount account, List<int> bytes) async {
  final drive = cloudDriveFor(account);
  if (drive == null) throw const CloudException('unknown drive');
  final folder = await drive.ensureFolder(drive.rootId, cloudBackupFolder);
  await drive.upload(folder, cloudBackupFile, bytes);
}

/// 读取网盘中的歌单备份；没有备份时返回 null。
Future<List<int>?> readCloudBackup(CloudAccount account) async {
  final drive = cloudDriveFor(account);
  if (drive == null) throw const CloudException('unknown drive');
  CloudFile? folder;
  for (final f in await drive.list(drive.rootId)) {
    if (f.isDir && f.name == cloudBackupFolder) folder = f;
  }
  if (folder == null) return null;
  for (final f in await drive.list(folder.id)) {
    if (!f.isDir && f.name == cloudBackupFile) return drive.readSmall(f.id);
  }
  return null;
}

/// 本地歌曲上传到网盘时的默认子文件夹，完整路径为网盘根目录下的「Muselo/Music」。
const cloudUploadFolder = 'Music';

/// 单个文件的上传上限（100MB）：上传接口需要把整个文件读入内存，过大的文件容易耗尽内存或超出网盘单次上传限制。
const cloudUploadMaxBytes = 100 * 1024 * 1024;

/// 上传结果：已上传，或网盘中已有同名同大小的文件而跳过。
enum CloudUploadResult { uploaded, exists }

/// 文件超过 [cloudUploadMaxBytes] 时抛出。
class CloudUploadTooLarge implements Exception {
  const CloudUploadTooLarge();
}

/// 上传队列：同一时间只上传一首，多首依次排队，避免同时把多个大文件读入内存。
Future<void> _uploadQueue = Future.value();

/// 上传目标文件夹：网盘中的文件夹 id 与从根目录起的路径（路径用于显示，如「Muselo/Music」）。
class CloudUploadTarget {
  final String folderId;
  final List<({String id, String name})> path;
  const CloudUploadTarget(this.folderId, this.path);

  /// 显示用路径，根目录为 `/`。
  String get display => path.isEmpty ? '/' : path.map((p) => p.name).join('/');

  Map<String, dynamic> toJson() => {
    'path': [for (final p in path) {'id': p.id, 'name': p.name}],
  };

  /// 从保存的数据还原；数据损坏时返回 null，路径为空时表示根目录 [rootId]。
  static CloudUploadTarget? fromJson(Object? raw, String rootId) {
    if (raw is! Map || raw['path'] is! List) return null;
    final path = <({String id, String name})>[];
    for (final p in raw['path'] as List) {
      if (p is! Map || p['id'] is! String || p['name'] is! String) return null;
      path.add((id: p['id'] as String, name: p['name'] as String));
    }
    return CloudUploadTarget(path.isEmpty ? rootId : path.last.id, path);
  }
}

/// 每个账号上次选择的上传文件夹：账号 id → [CloudUploadTarget.toJson]。
const _uploadTargetsKey = '@cloud_upload_targets';

/// 上次上传到 [account] 时选择的文件夹；没有记录时为 null（调用方默认使用「Muselo/Music」）。
Future<CloudUploadTarget?> lastCloudUploadTarget(CloudAccount account, String rootId) async {
  final raw = await getData<dynamic>(_uploadTargetsKey);
  return raw is Map ? CloudUploadTarget.fromJson(raw[account.id], rootId) : null;
}

/// 记住本次上传到 [account] 时选择的文件夹。
Future<void> saveCloudUploadTarget(CloudAccount account, CloudUploadTarget target) async {
  final raw = await getData<dynamic>(_uploadTargetsKey);
  final map = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  map[account.id] = target.toJson();
  await saveData(_uploadTargetsKey, map);
}

/// 把本地歌曲（连同同名 .lrc 歌词）上传到网盘的 [folderId] 文件夹；为 null 时上传到「Muselo/Music」。
///
/// 文件夹中已有同名且大小相同的文件时不重复上传，返回 [CloudUploadResult.exists]；同名但大小不同时覆盖。
/// 上传在全局队列中依次进行，[onStart] 在排到这首、真正开始上传时调用（上传列表据此从「等待中」变为「上传中」）。
/// 文件超过上限时抛 [CloudUploadTooLarge]。
Future<CloudUploadResult> uploadLocalSong(CloudAccount account, String filePath, {String? folderId, void Function()? onStart}) {
  final task = _uploadQueue.then((_) {
    onStart?.call();
    return _uploadLocalSong(account, filePath, folderId);
  });
  // 队列只用于排序：前一首失败不应阻塞后面的上传。
  _uploadQueue = task.then((_) {}, onError: (_) {});
  return task;
}

Future<CloudUploadResult> _uploadLocalSong(CloudAccount account, String filePath, String? folderId) async {
  final drive = cloudDriveFor(account);
  if (drive == null) throw const CloudException('unknown drive');
  final file = File(filePath);
  final size = await file.length();
  if (size > cloudUploadMaxBytes) throw const CloudUploadTooLarge();
  final name = filePath.split(Platform.pathSeparator).last;
  final folder = folderId ?? await drive.ensureFolder(await drive.ensureFolder(drive.rootId, cloudBackupFolder), cloudUploadFolder);
  final existing = {for (final f in await drive.list(folder)) if (!f.isDir) f.name: f.size};

  final dot = filePath.lastIndexOf('.');
  final lrc = File('${dot > 0 ? filePath.substring(0, dot) : filePath}.lrc');
  Future<void> uploadLyric() async {
    if (!await lrc.exists()) return;
    final lrcName = lrc.path.split(Platform.pathSeparator).last;
    final bytes = await lrc.readAsBytes();
    if (existing[lrcName] == bytes.length) return;
    await drive.upload(folder, lrcName, bytes);
  }

  if (existing[name] == size) {
    await uploadLyric();
    return CloudUploadResult.exists;
  }
  await drive.upload(folder, name, await file.readAsBytes());
  await uploadLyric();
  log.info('[网盘] 已上传 $name 到 ${account.provider}');
  return CloudUploadResult.uploaded;
}
