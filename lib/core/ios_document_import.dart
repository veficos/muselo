import 'package:flutter/services.dart';

import '../utils/fs.dart' show externalStorageDirectoryPath;

// iOS 从「文件」App 导入歌曲（原生 documentImport 通道）。
//
// 沙盒外的文件只在系统选择器授予的临时访问期间可读，应用重启后就失效；所以原生侧在授权期间把歌曲
// （连同同名 .lrc）复制到 Documents 下的导入文件夹，歌单记录的是副本路径。
// 已经在 Documents（「文件」› 我的 iPhone › Muselo）里的文件原地使用，不复制。

/// 导入副本所在的文件夹（位于 Documents 下）。本地文件夹歌单同步会跳过它，避免与导入的目标歌单重复。
const iosImportDirName = 'Imported Music';

const _channel = MethodChannel('com.muselo.app/documentImport');

/// 一次导入的结果。
class IosAudioImportResult {
  /// 可加入歌单的歌曲路径：新复制的、目标位置已有相同文件的，以及原本就在 Documents 里的。
  final List<String> files;
  /// 新复制的歌曲数。
  final int copied;

  /// 目标位置已有相同文件、无需复制的歌曲数。
  final int existing;

  /// 无法读取的歌曲数：iCloud 下载失败、位置不允许访问或文件损坏。
  final int failed;

  /// 用户在复制途中取消；此时 [files] 只含取消前已就绪的歌曲。
  final bool cancelled;

  /// 选择的是文件夹时的文件夹名。
  final String? folderName;

  const IosAudioImportResult({required this.files, this.copied = 0, this.existing = 0, this.failed = 0, this.cancelled = false, this.folderName});

  factory IosAudioImportResult.fromMap(Map<String, dynamic> map) => IosAudioImportResult(
    files: [for (final f in (map['files'] as List? ?? const [])) '$f'],
    copied: (map['copied'] as num?)?.toInt() ?? 0,
    existing: (map['existing'] as num?)?.toInt() ?? 0,
    failed: (map['failed'] as num?)?.toInt() ?? 0,
    cancelled: map['cancelled'] == true,
    folderName: map['folderName'] as String?,
  );
}

/// 打开系统文件选择器：[folder] 为 true 时选一个文件夹（递归导入其中的歌曲），否则可多选歌曲文件。
///
/// 用户关闭选择器时返回 null。复制过程中通过 [onProgress] 报告（已处理数, 总数）；回调只在本次调用期间有效。
Future<IosAudioImportResult?> pickIosAudio({required bool folder, void Function(int done, int total)? onProgress}) async {
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'importProgress' && call.arguments is List) {
      final args = call.arguments as List;
      onProgress?.call((args[0] as num).toInt(), (args[1] as num).toInt());
    }
  });
  try {
    final documents = externalStorageDirectoryPath;
    final map = await _channel.invokeMapMethod<String, dynamic>('pickAudio', [folder ? 'folder' : 'files', '$documents/$iosImportDirName', documents]);
    return map == null ? null : IosAudioImportResult.fromMap(map);
  } finally {
    _channel.setMethodCallHandler(null);
  }
}

/// 停止正在进行的复制；已复制的歌曲仍会在 [pickIosAudio] 的结果中返回。
Future<void> cancelIosAudioImport() => _channel.invokeMethod<void>('cancelImport');
