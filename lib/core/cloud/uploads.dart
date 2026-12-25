import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/types.dart';
import '../../utils/log.dart';
import '../share.dart' show localMusicFilePath;
import 'downloads.dart';
import 'library.dart';
import 'models.dart';

/// 上传任务状态。尚未下载到本机的在线/网盘歌曲依次经历 下载中 → 等待中 → 上传中，
/// 最终为 完成、已存在（网盘里已有同名文件）或失败。
enum UploadStatus { downloading, waiting, uploading, done, exists, failed }

/// 歌曲在本机没有文件，也无法下载（例如本地文件已被删除）。
class CloudNoUploadFile implements Exception {
  const CloudNoUploadFile();
}

/// 上传列表中的一首歌。状态变化时通知监听者（列表行和 [CloudUploads]）。
class UploadTask extends ChangeNotifier {
  UploadTask._(this.key, this.musicInfo, this.account, this.target, this.driveLabel);

  /// 任务唯一键：`账号|文件夹|来源|歌曲id|序号`。
  final String key;
  final MusicInfo musicInfo;
  final CloudAccount account;
  final CloudUploadTarget target;

  /// 上传位置描述（「账号/文件夹」），仅用于显示。
  final String driveLabel;

  UploadStatus status = UploadStatus.waiting;

  /// 失败时的原始异常。
  Object? error;

  /// 下载阶段对应的下载任务，用于显示下载进度；下载结束后清空。
  DownloadTask? download;

  Completer<CloudUploadResult>? _result;

  String get name => musicInfo.name;
  String get singer => musicInfo.singer;
  bool get active => status == UploadStatus.downloading || status == UploadStatus.waiting || status == UploadStatus.uploading;
  bool get finished => !active;

  /// 下载阶段的进度（0–1），未知时为 null。
  double? get downloadProgress => download?.progress;

  void _set(UploadStatus s) {
    status = s;
    notifyListeners();
  }

  void _downloadChanged() => notifyListeners();
}

/// 返回歌曲在本机的文件路径：本地音乐和已下载歌曲直接可用；在线/网盘歌曲尚未下载时返回 null。
Future<String?> existingSongFile(MusicInfo song) => localMusicFilePath(song);

/// 「上传到网盘」任务列表（单例）。
///
/// 每首歌排队逐首上传；本机没有文件的歌曲先加入下载列表下载到本机再上传。失败任务可重试或移除。
/// 列表只存在内存里，应用重启后清空。
class CloudUploads {
  CloudUploads._();
  static final instance = CloudUploads._();

  /// 全部任务，新加入的在前。
  final tasks = ValueNotifier<List<UploadTask>>(const []);

  /// 进行中的任务数，用作下载与上传列表按钮的角标。
  final activeCount = ValueNotifier<int>(0);

  int _seq = 0;

  /// 加入上传列表并返回上传结果。
  ///
  /// 同一首歌上传到同一位置且仍在进行时复用原任务；已结束的同键旧任务会被替换。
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

  /// 执行一次上传流程；返回的 future 失败时也已挂上空错误处理，避免未处理异常。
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

  /// 重新上传一个失败的任务，其它状态的任务忽略。
  void retry(UploadTask task) {
    if (task.status != UploadStatus.failed) return;
    _run(task);
  }

  /// 从列表中移除任务。进行中的任务不能移除，因为它已排进上传队列。
  void remove(UploadTask task) {
    if (task.active) return;
    task.removeListener(_changed);
    tasks.value = [
      for (final t in tasks.value)
        if (!identical(t, task)) t,
    ];
    _changed();
  }

  /// 清除所有已结束（完成、已存在、失败）的任务。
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
