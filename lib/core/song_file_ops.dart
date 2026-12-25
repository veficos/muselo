import 'dart:async';
import 'dart:io';

import '../config/constant.dart';
import '../models/types.dart';
import '../store/list/state.dart';
import '../utils/audio_tag_writer.dart';
import 'cloud/accounts.dart' show cloudAccountById, cloudDriveFor;
import 'cloud/drive.dart';
import 'cloud/library.dart';
import 'cloud/models.dart';
import 'list.dart';
import 'local_music.dart' show LocalMusicLibrary;
import 'online_download.dart' show retargetOnlineDownloadPath;

// 歌曲文件管理：本地歌曲改歌名（写入标签）与改文件名，网盘歌曲改名、移动、删除。
//
// 操作成功后，所有列表里的这首歌都换成新的歌曲信息（文件名或文件 id 变了，歌曲 id 也随之改变）；
// 网盘删除则从所有列表里移除。界面（提示框、确认、选文件夹）在 components/song_file_actions.dart。

/// 文件名里不允许出现的字符（Windows 最严格，各平台统一按它检查）。
final _invalidName = RegExp(r'[\\/:*?"<>|\x00-\x1f]');

/// 检查用户输入的文件名（不含扩展名）：去掉首尾空白后不能为空、不能含非法字符、不能以点结尾。
/// 合法时返回整理后的名字，否则返回 null。
String? normalizeSongFileBase(String input) {
  final name = input.trim();
  if (name.isEmpty || name == '.' || name == '..' || name.endsWith('.') || _invalidName.hasMatch(name)) return null;
  return name;
}

/// 文件操作失败的原因，界面按 [code] 显示对应提示。
class SongFileException implements Exception {
  /// exists：目标文件已存在；invalid：文件名不合法；missing：本地文件不存在；unsupported：格式或网盘不支持；
  /// failed：其他错误，详情在 [cause]。
  final String code;
  final Object? cause;
  const SongFileException(this.code, [this.cause]);
  @override
  String toString() => 'SongFileException($code${cause == null ? '' : ': $cause'})';
}

// ---------------------------------------------------------------- 列表同步

/// 需要同步的列表：我的列表（含播放列表、我的收藏）和稍后播放的临时列表。
List<String> get _listIds => [for (final l in listState.allList) l['id'].toString(), ListIds.temp];

/// 把所有列表里 id 为 [oldId] 的歌曲换成 [newInfo]，位置不变。
Future<void> replaceSongEverywhere(String oldId, MusicInfo newInfo) async {
  for (final listId in _listIds) {
    final musics = await getListMusics(listId);
    if (!musics.any((m) => m.id == oldId)) continue;
    // 新 id 已在同一列表里（极少见：改回了列表里另一首的文件名）时只保留一份。
    final hasNew = newInfo.id != oldId && musics.any((m) => m.id == newInfo.id);
    await overwriteListMusics(listId, [
      for (final m in musics)
        if (m.id == oldId)
          if (!hasNew) newInfo else ...[]
        else
          m,
    ]);
  }
}

/// 从所有列表里移除 id 为 [id] 的歌曲。
Future<void> removeSongEverywhere(String id) async {
  for (final listId in _listIds) {
    final musics = await getListMusics(listId);
    if (musics.any((m) => m.id == id)) await removeListMusics(listId, [id]);
  }
}

// ---------------------------------------------------------------- 本地歌曲

/// 本地歌曲的文件路径；不是本地歌曲时返回 null。
String? localSongPath(MusicInfo m) {
  if (!m.isLocal) return null;
  final p = m.meta['filePath']?.toString() ?? '';
  return p.isEmpty ? null : p;
}

/// 能写入歌名标签的格式（与 audio_tag_writer.dart 支持的一致）。
const _tagWritableExts = {'mp3', 'flac', 'm4a', 'mp4', 'aac', 'ogg', 'oga', 'opus'};

String _extOf(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(dot + 1) : '';
}

String _baseOf(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

/// 本地歌曲的文件名（不含扩展名），用作改名框的初始文字。
String localSongFileBase(MusicInfo m) => _baseOf(localSongPath(m) ?? '');

/// 本地歌曲能否改歌名：文件格式支持写标签。文件是否存在由调用方在操作时检查。
bool canRenameLocalTitle(MusicInfo m) {
  final path = localSongPath(m);
  return path != null && _tagWritableExts.contains(_extOf(path).toLowerCase());
}

/// 本地歌曲能否改文件名。
bool canRenameLocalFile(MusicInfo m) => localSongPath(m) != null;

/// 把歌名写入本地文件的标签，并更新所有列表里的这首歌。歌曲 id（文件路径）不变。
Future<void> renameLocalTitle(MusicInfo m, String title) async {
  final path = localSongPath(m);
  if (path == null) throw const SongFileException('unsupported');
  final name = title.trim();
  if (name.isEmpty) throw const SongFileException('invalid');
  if (!await File(path).exists()) throw const SongFileException('missing');
  try {
    await writeAudioTags(path, title: name);
  } on UnsupportedError catch (e) {
    throw SongFileException('unsupported', e);
  } catch (e) {
    throw SongFileException('failed', e);
  }
  await replaceSongEverywhere(m.id, {...jsonClone(m) as Map<String, dynamic>, 'name': name});
  // 本地音乐库按 路径 + 修改时间 缓存标签，重新扫描时会读到新歌名。
  _rescanLocalLibrary();
}

/// 把本地文件改名为 [newBase]（不含扩展名，扩展名保持不变），同名歌词文件一起改名；
/// 更新所有列表与下载记录，返回新的歌曲信息。
Future<MusicInfo> renameLocalFile(MusicInfo m, String newBase) async {
  final path = localSongPath(m);
  if (path == null) throw const SongFileException('unsupported');
  final base = normalizeSongFileBase(newBase);
  if (base == null) throw const SongFileException('invalid');
  final file = File(path);
  if (!await file.exists()) throw const SongFileException('missing');
  final ext = _extOf(path);
  final dir = file.parent.path;
  final sep = Platform.pathSeparator;
  final newPath = '$dir$sep$base${ext.isEmpty ? '' : '.$ext'}';
  if (newPath == path) return m;
  // 只改大小写时（Windows / macOS 文件系统不区分大小写）exists 会报已存在，这种情况允许改。
  if (newPath.toLowerCase() != path.toLowerCase() && await File(newPath).exists()) throw const SongFileException('exists');
  try {
    await file.rename(newPath);
  } catch (e) {
    throw SongFileException('failed', e);
  }
  final lrc = File('$dir$sep${_baseOf(path)}.lrc');
  if (await lrc.exists()) {
    try {
      await lrc.rename('$dir$sep$base.lrc');
    } catch (_) {}
  }
  final info = jsonClone(m) as Map<String, dynamic>;
  info['id'] = newPath;
  info.meta
    ..['filePath'] = newPath
    ..['songId'] = newPath;
  await replaceSongEverywhere(m.id, info);
  await retargetOnlineDownloadPath(path, newPath);
  await retargetCloudDownloadPath(path, newPath);
  _rescanLocalLibrary();
  return info;
}

// ---------------------------------------------------------------- 网盘歌曲

/// 网盘歌曲所在的账号、网盘实例与文件信息；不是网盘歌曲、账号已删除或已过期时返回 null。
({CloudAccount account, CloudDrive drive, Map<String, dynamic> cloud})? cloudSongTarget(MusicInfo m) {
  final c = cloudMetaOf(m);
  if (c == null) return null;
  final account = cloudAccountById(c['account'] as String);
  if (account == null || account.expired) return null;
  final drive = cloudDriveFor(account);
  return drive == null ? null : (account: account, drive: drive, cloud: c);
}

/// 网盘文件名（含扩展名）；记录里没有时用「歌名.扩展名」。
String _cloudFileName(MusicInfo m, Map<String, dynamic> c) {
  final name = c['name']?.toString() ?? '';
  if (name.isNotEmpty) return name;
  final ext = m.meta['ext']?.toString() ?? '';
  return ext.isEmpty ? m.name : '${m.name}.$ext';
}

/// 网盘歌曲的文件名（不含扩展名），用作改名框的初始文字。
String cloudSongFileBase(MusicInfo m) {
  final c = cloudMetaOf(m);
  return c == null ? '' : _baseOf(_cloudFileName(m, c));
}

/// 文件 id 或文件名变了之后的新歌曲信息：按新文件重新生成，保留已知的时长与封面。
MusicInfo _cloudInfoAfter(MusicInfo m, CloudAccount account, String fileId, String fileName, String? lrcId) {
  final c = cloudMetaOf(m)!;
  final info = cloudMusicInfo(
    account,
    CloudFile(id: fileId, name: fileName, isDir: false, size: (c['size'] as num?)?.toInt() ?? 0),
    lrcFileId: lrcId,
  );
  if (info['interval'] == null && m.interval != null) info['interval'] = m.interval;
  final pic = m.meta['picUrl']?.toString() ?? '';
  if (pic.isNotEmpty && (info.meta['picUrl']?.toString() ?? '').isEmpty) info.meta['picUrl'] = pic;
  return info;
}

/// 把网盘歌曲改名为 [newBase]（不含扩展名），同名歌词文件一起改名；更新所有列表与下载记录。
Future<MusicInfo> renameCloudSong(MusicInfo m, String newBase) async {
  final t = cloudSongTarget(m);
  if (t == null || !t.drive.canRename) throw const SongFileException('unsupported');
  final base = normalizeSongFileBase(newBase);
  if (base == null) throw const SongFileException('invalid');
  final oldName = _cloudFileName(m, t.cloud);
  final ext = _extOf(oldName);
  final newName = ext.isEmpty ? base : '$base.$ext';
  if (newName == oldName) return m;
  final fileId = t.cloud['file'] as String;
  final String newId;
  try {
    newId = await t.drive.rename(fileId, newName);
  } on CloudException catch (e) {
    throw SongFileException('failed', e);
  }
  var lrc = t.cloud['lrc']?.toString();
  if (lrc != null) {
    try {
      lrc = await t.drive.rename(lrc, '$base.lrc');
    } catch (_) {}
  }
  final info = _cloudInfoAfter(m, t.account, newId, newName, lrc);
  await retargetCloudDownload(t.account.id, fileId, newId);
  await replaceSongEverywhere(m.id, info);
  return info;
}

/// 把网盘歌曲移到同一账号的文件夹 [folderId]，同名歌词文件一起移动；更新所有列表与下载记录。
Future<MusicInfo> moveCloudSong(MusicInfo m, String folderId) async {
  final t = cloudSongTarget(m);
  if (t == null || !t.drive.canMove) throw const SongFileException('unsupported');
  final fileId = t.cloud['file'] as String;
  final String newId;
  try {
    newId = await t.drive.move(fileId, folderId);
  } on CloudException catch (e) {
    throw SongFileException('failed', e);
  }
  var lrc = t.cloud['lrc']?.toString();
  if (lrc != null) {
    try {
      lrc = await t.drive.move(lrc, folderId);
    } catch (_) {}
  }
  final info = _cloudInfoAfter(m, t.account, newId, _cloudFileName(m, t.cloud), lrc);
  await retargetCloudDownload(t.account.id, fileId, newId);
  await replaceSongEverywhere(m.id, info);
  return info;
}

/// 从网盘删除歌曲文件（有回收站的网盘放进回收站）及同名歌词文件，并从所有列表移除。
/// 已下载到本机的副本保留不动。
Future<void> deleteCloudSong(MusicInfo m) async {
  final t = cloudSongTarget(m);
  if (t == null || !t.drive.canDelete) throw const SongFileException('unsupported');
  try {
    await t.drive.delete(t.cloud['file'] as String);
  } on CloudException catch (e) {
    throw SongFileException('failed', e);
  }
  final lrc = t.cloud['lrc']?.toString();
  if (lrc != null) {
    try {
      await t.drive.delete(lrc);
    } catch (_) {}
  }
  await removeSongEverywhere(m.id);
}

/// 改名后立即重扫本地音乐库（已扫描过时）。PC 的目录监视只关心增删，
/// 原地改写标签不会触发，所以两个平台都在这里主动扫一次。
void _rescanLocalLibrary() {
  final lib = LocalMusicLibrary.instance;
  if (lib.loaded) unawaited(lib.scan());
}
