import 'package:flutter/widgets.dart';

import '../core/cloud/models.dart' show CloudException;
import '../core/song_file_ops.dart';
import '../lang/i18n.dart';
import '../models/types.dart';
import '../screens/cloud_drive/actions.dart' show cloudErrorText;
import '../screens/cloud_drive/folder_picker.dart' show showCloudFolderPicker;
import '../utils/log.dart';
import '../utils/tools.dart' show confirmDialog, toast;
import 'ios/ios_text_prompt.dart';

// 歌曲菜单里文件管理项的界面部分：输入框、确认框、选择文件夹与结果提示。实际操作在 core/song_file_ops.dart。

/// 歌曲菜单可以显示的文件管理项（菜单项 id → 是否可用），按显示顺序排列。
///
/// 本地歌曲：renameTitle（改歌名，需格式支持写标签）、renameFile；
/// 网盘歌曲：按所在网盘的能力显示 cloudRename、cloudMove、cloudDelete（账号已过期时都不显示）。
List<String> songFileActionsOf(MusicInfo m) {
  if (m.isLocal) {
    return [
      if (canRenameLocalTitle(m)) 'renameTitle',
      if (canRenameLocalFile(m)) 'renameFile',
    ];
  }
  final t = cloudSongTarget(m);
  if (t == null) return const [];
  return [
    if (t.drive.canRename) 'cloudRename',
    if (t.drive.canMove) 'cloudMove',
    if (t.drive.canDelete) 'cloudDelete',
  ];
}

/// 菜单项文字的 i18n 键。
String songFileActionLabelKey(String action) => switch (action) {
      'renameTitle' => 'song_rename_title',
      'renameFile' || 'cloudRename' => 'song_rename_file',
      'cloudMove' => 'song_cloud_move',
      'cloudDelete' => 'song_cloud_delete',
      _ => action,
    };

/// 执行菜单项 [action]；不是文件管理项时返回 false，由调用方继续处理。
Future<bool> handleSongFileAction(BuildContext context, String action, MusicInfo m) async {
  switch (action) {
    case 'renameTitle':
      await _renameTitle(context, m);
    case 'renameFile':
      await _renameFile(context, m, cloud: false);
    case 'cloudRename':
      await _renameFile(context, m, cloud: true);
    case 'cloudMove':
      await _move(context, m);
    case 'cloudDelete':
      await _delete(m);
    default:
      return false;
  }
  return true;
}

String _errorText(Object e) {
  if (e is SongFileException) {
    return switch (e.code) {
      'exists' => i18n.t('song_file_exists'),
      'invalid' => i18n.t('song_file_name_invalid'),
      'missing' => i18n.t('song_file_missing'),
      'unsupported' => i18n.t('song_file_unsupported'),
      _ => e.cause is CloudException ? cloudErrorText(e.cause!) : '${e.cause ?? e}',
    };
  }
  return '$e';
}

Future<void> _run(String okKey, Future<void> Function() action) async {
  try {
    await action();
    toast(i18n.t(okKey));
  } catch (e) {
    log.warn('[歌曲文件] 操作失败：$e');
    toast(i18n.t('song_file_failed', {'reason': _errorText(e)}), 'long');
  }
}

Future<void> _renameTitle(BuildContext context, MusicInfo m) async {
  final input = await showIosTextPrompt(
    context: context,
    title: i18n.t('song_rename_title'),
    message: i18n.t('song_rename_title_tip'),
    initialText: m.name,
    confirmLabel: i18n.t('list_rename_button'),
  );
  final name = input?.trim() ?? '';
  if (name.isEmpty || name == m.name) return;
  await _run('song_rename_done', () => renameLocalTitle(m, name));
}

Future<void> _renameFile(BuildContext context, MusicInfo m, {required bool cloud}) async {
  final current = cloud ? cloudSongFileBase(m) : localSongFileBase(m);
  final input = await showIosTextPrompt(
    context: context,
    title: i18n.t('song_rename_file'),
    message: i18n.t('song_rename_file_tip'),
    initialText: current,
    confirmLabel: i18n.t('list_rename_button'),
  );
  if (input == null || input.trim() == current) return;
  if (normalizeSongFileBase(input) == null) {
    toast(i18n.t('song_file_name_invalid'), 'long');
    return;
  }
  await _run('song_rename_done', () async {
    if (cloud) {
      await renameCloudSong(m, input);
    } else {
      await renameLocalFile(m, input);
    }
  });
}

Future<void> _move(BuildContext context, MusicInfo m) async {
  final t = cloudSongTarget(m);
  if (t == null) return;
  final target = await showCloudFolderPicker(
    context,
    t.account,
    title: i18n.t('song_cloud_move_pick'),
    confirmLabel: i18n.t('song_cloud_move_here'),
    remember: false,
  );
  if (target == null) return;
  await _run('song_cloud_move_done', () => moveCloudSong(m, target.folderId));
}

Future<void> _delete(MusicInfo m) async {
  final ok = await confirmDialog(
    title: i18n.t('song_cloud_delete_title'),
    message: i18n.t('song_cloud_delete_tip', {'name': m.name}),
    confirmButtonText: i18n.t('song_cloud_delete'),
    destructive: true,
  );
  if (!ok) return;
  await _run('song_cloud_delete_done', () => deleteCloudSong(m));
}
