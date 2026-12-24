import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/types.dart';
import '../../utils/log.dart';
import '../share.dart' show localMusicFilePath;
import 'downloads.dart';
import 'library.dart';
import 'models.dart';

/// 上传任务的状态：还没下载的在线 / 网盘歌曲先「下载中」，再排队「等待中」，然后「上传中」。
enum UploadStatus { downloading, waiting, uploading, done, exists, failed }

/// 歌曲在本机没有文件、也不能下载（本地文件已不存在等）。
class CloudNoUploadFile implements Exception {
  const CloudNoUploadFile();
}

/// 上传列表中的一首歌。状态变化时通知自身的监听者（列表行）与 [CloudUploads]。
class UploadTask extends ChangeNotifier {
  UploadTask._(this.key, this.musicInfo, this.account, this.target, this.driveLabel);

  final String key;
  final MusicInfo musicInfo;
  final CloudAccount account;
  final CloudUploadTarget target;

  /// 上传位置（「账号/文件夹」），显示用
  final String driveLabel;

  UploadStatus status = UploadStatus.waiting;

  /// 失败原因（原始异常）
  Object? error;

  /// 先下载时对应的下载任务（显示下载进度）
  DownloadTask? download;

  Completer<CloudUploadResult>? _result;

  String get name => musicInfo.name;
  String get singer => musicInfo.singer;
  bool get active => status == UploadStatus.downloading || status == UploadStatus.waiting || status == UploadStatus.uploading;
  bool get finished => !active;

  /// 下载阶段的进度（0–1，未知为 null）
  double? get downloadProgress => download?.progress;

  void _set(UploadStatus s) {
    status = s;
    notifyListeners();
  }

  void _downloadChanged() => notifyListeners();
}

/// 歌曲在本机的文件：本地音乐与已下载的歌曲直接用；在线、网盘歌曲还没下载时返回 null（需要先下载）。
Future<String?> existingSongFile(MusicInfo song) => localMusicFilePath(song);

/// 上传到网盘的列表：任务排队逐首上传（还没下载的歌曲先加入下载列表下载到本机），可重试与移除。
/// 列表只保存在内存里（应用重启后清空）。
class CloudUploads {
  CloudUploads._();
  static final instance = CloudUploads._();

  /// 列表（新加入的在前）
  final tasks = ValueNotifier<List<UploadTask>>(const []);

  /// 进行中的数量（下载与上传列表按钮的角标）
  final activeCount = ValueNotifier<int>(0);

  int _seq = 0;

  /// 加入上传列表，返回上传结果。同一首歌上传到同一位置且仍在进行时复用。
  Future<CloudUploadResult> add(MusicInfo song, CloudAccount account, CloudUploadTarget target, String driveLabel) {
    final key = '${account.id}|${target.folderId}|${song.source}|${song.id}';
    for (final t in tasks.value) {
      if (t.key == key && t.active) return t._result!.future;
    }
    tasks.value = [
      for (final t in tasks.value)
        if (t.key != key) t,
    ];
    final task = UploadTask._('$key|${_seq++}', song, account, target, driveLabel)..addListener(_changed);
    tasks.value = [task, ...tasks.value];
    return _run(task);
  }

  Future<CloudUploadResult> _run(UploadTask task) {
    final result = Completer<CloudUploadResult>();
    task
      .._result = result
      ..error = null;
    unawaited(result.future.then<void>((_) {}, onError: (Object _) {}));
    () async {
      try {
        var path = await existingSongFile(task.musicInfo);
        if (path == null) {
          if (task.musicInfo.source == 'local' || songDownloadKeyOf(task.musicInfo) == null) throw const CloudNoUploadFile();
          task._set(UploadStatus.downloading);
          final future = CloudDownloads.instance.add(task.musicInfo);
          final key = songDownloadKeyOf(task.musicInfo);
          task.download = key == null ? null : CloudDownloads.instance.taskOf(key);
          task.download?.addListener(task._downloadChanged);
          try {
            path = await future;
          } finally {
            task.download?.removeListener(task._downloadChanged);
            task.download = null;
          }
        }
        task._set(UploadStatus.waiting);
        final r = await uploadLocalSong(task.account, path, folderId: task.target.folderId, onStart: () => task._set(UploadStatus.uploading));
        task._set(r == CloudUploadResult.exists ? UploadStatus.exists : UploadStatus.done);
        result.complete(r);
      } catch (e) {
        log.warn('[网盘] 上传 ${task.name} 失败：$e');
        task.error = e;
        task._set(UploadStatus.failed);
        result.completeError(e);
      }
    }();
    return result.future;
  }

  /// 重新上传失败的任务
  void retry(UploadTask task) {
    if (task.status != UploadStatus.failed) return;
    _run(task);
  }

  /// 从列表中移除（进行中的不能移除：已排进上传队列）
  void remove(UploadTask task) {
    if (task.active) return;
    task.removeListener(_changed);
    tasks.value = [
      for (final t in tasks.value)
        if (!identical(t, task)) t,
    ];
    _changed();
  }

  /// 清除已完成与失败的任务
  void clearFinished() {
    final keep = <UploadTask>[];
    for (final t in tasks.value) {
      if (t.active) {
        keep.add(t);
      } else {
        t.removeListener(_changed);
      }
    }
    tasks.value = keep;
    _changed();
  }

  void _changed() {
    activeCount.value = tasks.value.where((t) => t.active).length;
  }
}
