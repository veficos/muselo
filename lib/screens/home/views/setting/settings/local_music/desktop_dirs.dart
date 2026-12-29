import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../core/common.dart';
import '../../../../../../core/desktop_music_dirs.dart';
import '../../../../../../core/local_music.dart';
import '../../../../../../desktop/path_row.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../utils/tools.dart' show showFailureAlert;

/// 设置 › 本地音乐（PC）：管理扫描的音乐文件夹（添加 / 移除）与歌曲下载目录（更改 / 打开 / 恢复默认）。
/// 改动后立即重新扫描本地音乐（core/local_music.dart）；文件夹之后的变化由文件监视自动触发扫描。
class DesktopMusicDirs extends StatefulWidget {
  const DesktopMusicDirs({super.key});
  @override
  State<DesktopMusicDirs> createState() => _DesktopMusicDirsState();
}

class _DesktopMusicDirsState extends State<DesktopMusicDirs> {
  List<String> _folders = const [];
  String _defaultDownloads = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final folders = await desktopMusicFolders();
    final downloads = await defaultDesktopDownloadDirectory();
    if (!mounted) return;
    setState(() {
      _folders = folders;
      _defaultDownloads = downloads;
    });
  }

  Future<void> _addFolder() async {
    final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: context.t('local_music_add_folder'));
    if (dir == null || !mounted) return;
    if (!await addDesktopMusicFolder(dir)) {
      // 选完文件夹后的结果说明用警告框（iOS 没有 toast），用户确认后再继续
      if (mounted) await showFailureAlert(context.t('local_music_folder_exists'), context: context);
      return;
    }
    await _load();
    LocalMusicLibrary.instance.scan();
  }

  Future<void> _removeFolder(String path) async {
    await removeDesktopMusicFolder(path);
    await _load();
    LocalMusicLibrary.instance.scan();
  }

  // 更改下载目录：所选目录不可写时提示并可重新选择。
  Future<void> _changeDownloads() async {
    final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: context.t('local_music_download_dir_change'));
    if (dir == null || !mounted) return;
    if (!await canWriteDirectory(dir)) {
      if (mounted) await showFailureAlert(context.t('local_music_download_dir_unwritable_title'), message: context.t('local_music_download_dir_unwritable'), onRetry: _changeDownloads, context: context);
      return;
    }
    updateSetting({'download.dir': dir});
    LocalMusicLibrary.instance.scan();
  }

  void _resetDownloads() {
    updateSetting({'download.dir': ''});
    LocalMusicLibrary.instance.scan();
  }

  // 打开前先确保目录存在（创建失败也照常尝试打开）。
  Future<void> _open(String path) async {
    await Directory(path).create(recursive: true).catchError((_) => Directory(path));
    await launchUrl(Uri.file(path));
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      IosSection(
        header: context.t('local_music_music_folders'),
        footer: context.t('local_music_music_folders_tip'),
        children: [
          for (final path in _folders)
            DesktopPathRow(
              key: ValueKey(path),
              path: path,
              leading: const IosIconTile(CupertinoIcons.folder_fill, muted: true),
              onOpen: () => _open(path),
              trailing: _RemoveButton(
                label: context.t('local_music_remove_folder'),
                color: IosColors.destructive(theme),
                onTap: () => _removeFolder(path),
              ),
            ),
          IosRow(title: context.t('local_music_add_folder'), tinted: true, onTap: _addFolder),
        ],
      ),
      SettingValueBuilder<dynamic>(
        settingKey: 'download.dir',
        builder: (context, value) {
          final custom = value?.toString().trim() ?? '';
          final current = custom.isNotEmpty ? custom : _defaultDownloads;
          return IosSection(
            header: context.t('local_music_download_dir'),
            footer: context.t('local_music_download_dir_tip'),
            children: [
              DesktopPathRow(
                path: current,
                badge: custom.isEmpty ? context.t('local_music_download_dir_default') : null,
                leading: const IosIconTile(CupertinoIcons.arrow_down_circle_fill, muted: true),
                onOpen: current.isEmpty ? null : () => _open(current),
              ),
              IosRow(title: context.t('local_music_download_dir_change'), tinted: true, onTap: _changeDownloads),
              IosRow(title: context.t('local_music_open_folder'), tinted: true, onTap: current.isEmpty ? null : () => _open(current)),
              if (custom.isNotEmpty)
                IosRow(title: context.t('local_music_download_dir_reset'), tinted: true, onTap: _resetDownloads),
            ],
          );
        },
      ),
    ]);
  }
}

// 路径行尾的「移除」图标按钮。
class _RemoveButton extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _RemoveButton({required this.label, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: MouseRegion(
      cursor: MouseCursor.defer, // 按钮用箭头指针，手形只留给链接
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(CupertinoIcons.minus_circle_fill, size: 18, color: color),
        ),
      ),
    ),
  );
}
