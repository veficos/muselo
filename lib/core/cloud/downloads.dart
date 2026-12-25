import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/types.dart';
import '../../utils/log.dart';
import '../local_music.dart' show LocalMusicLibrary;
import '../online_download.dart';
import 'library.dart';
import 'models.dart';

/// 歌曲在下载列表中的唯一标识；本地歌曲等不能下载的返回 null。
String? songDownloadKeyOf(MusicInfo musicInfo) => cloudDownloadKeyOf(musicInfo) ?? onlineDownloadKeyOf(musicInfo);

/// 下载任务的状态。
enum DownloadStatus { waiting, downloading, done, failed, canceled }

/// 下载列表中的一首歌。进度变化时通知自身的监听者（列表行）；[CloudDownloads] 也监听它以汇总状态。
class DownloadTask extends ChangeNotifier {
  DownloadTask._(this.key, this.musicInfo);

  /// 网盘歌曲为「账号 + 文件」，在线歌曲为「音源 + 歌曲 id」；同一首歌在列表中只出现一次。
  final String key;
  final MusicInfo musicInfo;

  DownloadStatus status = DownloadStatus.waiting;
  /// 已接收与总字节数；总数未知时为 0。
  int received = 0;
  int total = 0;

  /// 失败原因（原始异常，界面用 cloudErrorText 显示）。
  Object? error;

  /// 下载完成后的本地路径。
  String? path;

  CloudDownloadCancel? _cancel;
  Completer<String> _result = Completer<String>();
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  String get name => musicInfo.name;
  String get singer => musicInfo.singer;

  /// 下载进度 0–1；总大小未知时为 null。
  double? get progress => total > 0 ? (received / total).clamp(0.0, 1.0) : null;

  /// 等待中或下载中。
  bool get active => status == DownloadStatus.waiting || status == DownloadStatus.downloading;
  bool get finished => !active;

  /// 本次下载的结果；重试后换成新的 Future。
  Future<String> get result => _result.future;

  void _progress(int r, int t) {
    received = r;
    total = t;
    // 进度回调非常频繁，界面每 120ms 刷新一次足够；最后一次（已收满）总是通知。
    final now = DateTime.now();
    if (now.difference(_lastNotify) < const Duration(milliseconds: 120) && r < t) return;
    _lastNotify = now;
    notifyListeners();
  }

  void _set(DownloadStatus s) {
    status = s;
    notifyListeners();
  }
}

/// 歌曲下载列表（网盘、网络存储、媒体服务器与在线音源歌曲）：排队、限制并发、进度、取消与重试。
///
/// 列表只保存在内存中，应用重启后清空；已下载文件的记录由 [downloadCloudSong] 与 [downloadOnlineSong] 持久保存。
/// 下载成功后会刷新本地音乐库。
class CloudDownloads {
  CloudDownloads._();
  static final instance = CloudDownloads._();

  /// 同时下载的歌曲数上限。
  static const maxConcurrent = 2;

  /// 任务列表，新加入的在前。
  final tasks = ValueNotifier<List<DownloadTask>>(const []);

  /// 等待中与下载中的任务数（收藏页下载按钮的角标）。
  final activeCount = ValueNotifier<int>(0);

  /// 所有进行中任务的总体进度（0–1），任一下载中任务大小未知时为 null；用于按钮上的进度环。
  final overallProgress = ValueNotifier<double?>(null);

  /// 按 [songDownloadKeyOf] 的标识查找任务。
  DownloadTask? taskOf(String key) {
    for (final t in tasks.value) {
      if (t.key == key) return t;
    }
    return null;
  }

  /// 加入下载列表，返回本地路径的 Future。已在列表中的任务直接复用其结果；若它已失败或被取消则先重新开始。
  Future<String> add(MusicInfo musicInfo) {
    final key = songDownloadKeyOf(musicInfo);
    if (key == null) return Future.error(const CloudException('song cannot be downloaded'));
    final existing = taskOf(key);
    if (existing != null) {
      if (existing.status == DownloadStatus.failed || existing.status == DownloadStatus.canceled) retry(existing);
      return existing.result;
    }
    final task = DownloadTask._(key, musicInfo)..addListener(_changed);
    tasks.value = [task, ...tasks.value];
    _pump();
    return task.result;
  }

  /// 取消进行中的任务。下载中的任务由下载回调收尾；还在排队的立即标记为已取消。
  void cancel(DownloadTask task) {
    if (!task.active) return;
    task._cancel?.cancel();
    if (task.status == DownloadStatus.waiting) _finish(task, DownloadStatus.canceled, error: const CloudDownloadCanceled());
  }

  /// 重新开始失败或已取消的任务；进行中或已完成的忽略。
  void retry(DownloadTask task) {
    if (task.active || task.status == DownloadStatus.done) return;
    task
      ..received = 0
      ..total = 0
      ..error = null
      .._result = Completer<String>();
    task._set(DownloadStatus.waiting);
    _pump();
  }

  /// 从列表中移除任务（进行中的先取消）。
  void remove(DownloadTask task) {
    cancel(task);
    task.removeListener(_changed);
    tasks.value = [
      for (final t in tasks.value)
        if (!identical(t, task)) t,
    ];
    _changed();
  }

  /// 清除已完成、失败与已取消的任务。
  void clearFinished() {
    final keep = <DownloadTask>[];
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

  int get _running => tasks.value.where((t) => t.status == DownloadStatus.downloading).length;

  /// 在并发上限内启动等待中的任务。
  void _pump() {
    // 先加入的先下载：列表中新任务在前，所以从末尾开始找。
    for (final t in tasks.value.reversed) {
      if (_running >= maxConcurrent) break;
      if (t.status == DownloadStatus.waiting) _start(t);
    }
  }

  void _start(DownloadTask task) {
    final cancel = CloudDownloadCancel();
    task._cancel = cancel;
    task._set(DownloadStatus.downloading);
    final download = cloudDownloadKeyOf(task.musicInfo) != null ? downloadCloudSong : downloadOnlineSong;
    download(task.musicInfo, onProgress: task._progress, cancel: cancel).then(
      (path) {
        // 取消请求发出前恰好下载完成时，以完成为准。
        task
          ..path = path
          ..received = task.total > 0 ? task.total : task.received;
        _finish(task, DownloadStatus.done);
      },
      onError: (Object e) {
        if (cancel.isCanceled || e is CloudDownloadCanceled) {
          _finish(task, DownloadStatus.canceled, error: const CloudDownloadCanceled());
        } else {
          log.warn('[下载] ${task.name} 失败：$e');
          _finish(task, DownloadStatus.failed, error: e);
        }
      },
    );
  }

  void _finish(DownloadTask task, DownloadStatus status, {Object? error}) {
    task
      .._cancel = null
      ..error = error;
    task._set(status);
    final r = task._result;
    if (!r.isCompleted) {
      if (status == DownloadStatus.done) {
        r.complete(task.path);
        LocalMusicLibrary.instance.refreshAfterDownload();
      } else {
        r.completeError(error ?? const CloudException('download failed'));
        // 没有调用方等待结果时，避免触发未处理的异步异常。
        unawaited(r.future.catchError((Object _) => ''));
      }
    }
    _pump();
  }

  /// 重新汇总 [activeCount] 与 [overallProgress]。
  void _changed() {
    var active = 0, received = 0, total = 0;
    var unknown = false;
    for (final t in tasks.value) {
      if (!t.active) continue;
      active++;
      if (t.total > 0) {
        received += t.received;
        total += t.total;
      } else if (t.status == DownloadStatus.downloading) {
        unknown = true;
      }
    }
    activeCount.value = active;
    overallProgress.value = active == 0 || unknown || total == 0 ? null : (received / total).clamp(0.0, 1.0);
  }
}
