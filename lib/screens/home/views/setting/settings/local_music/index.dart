import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../config/constant.dart';
import '../../../../../../core/common.dart' show requestStoragePermission;
import '../../../../../../core/local_music.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../navigation/navigation.dart' as navigations;
import '../../../../../../store/common/state.dart';
import '../../../../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../components/section.dart';
import 'desktop_dirs.dart';

/// 设置 › 本地音乐：本机音乐的总数与所在文件夹。点「全部歌曲」（仅手机，PC 走侧边栏）或某个文件夹进入歌曲列表。
///
/// PC 另有音乐文件夹与下载目录的管理（desktop_dirs.dart）。首次进入时自动扫描；
/// Android 没有「所有文件访问」权限时只列出应用内下载的歌曲，并提供授权入口。
class LocalMusic extends StatefulWidget {
  const LocalMusic({super.key});
  @override
  State<LocalMusic> createState() => _LocalMusicState();
}

class _LocalMusicState extends State<LocalMusic> {
  final _library = LocalMusicLibrary.instance;

  @override
  void initState() {
    super.initState();
    _library.ensureLoaded();
  }

  String? get _homeId => commonState.componentIds[ComponentIds.home];

  Future<void> _grant() async {
    if (await requestStoragePermission() == true) await _library.scan();
  }

  // 「全部歌曲」行的状态文字：扫描中 / 读取标签中 / 歌曲总数。
  String _status(BuildContext context) {
    if (_library.scanning) return context.t('local_music_scanning');
    if (_library.pendingMetadata > 0) return context.t('local_music_reading', {'count': '${_library.pendingMetadata}'});
    return context.t('local_music_count', {'count': '${_library.songCount}'});
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _library,
    builder: (context, _) {
      final folders = _library.folders;
      final ready = _library.loaded && !_library.scanning;
      final main = Section(
        title: context.t('setting_local'),
        footer: context.t(_library.storageDenied ? 'local_music_tip_no_permission' : 'local_music_tip'),
        children: [
          IosRow(
            title: context.t('local_music_all'),
            value: _status(context),
            leading: const IosIconTile(CupertinoIcons.music_note_list),
            // PC：歌曲表格在侧边栏「本地音乐」里，这里只显示数量，不再作为第二个入口
            chevron: !isDesktopPlatform,
            onTap: !isDesktopPlatform && ready && _library.songCount > 0 ? () => navigations.pushLocalMusicScreen(_homeId) : null,
          ),
          IosRow(
            title: context.t('local_music_rescan'),
            tinted: true,
            onTap: _library.scanning ? null : _library.scan,
          ),
          if (_library.storageDenied)
            IosRow(
              title: context.t('local_music_grant'),
              tinted: true,
              onTap: _grant,
            ),
        ],
      );
      if (!ready || folders.isEmpty) {
        if (!isDesktopPlatform) return main;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [main, const DesktopMusicDirs()]);
      }
      // 文件夹单独成组；放进 Section 会吞掉上面一组的页脚
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        main,
        if (isDesktopPlatform) const DesktopMusicDirs(),
        IosSection(header: context.t('local_music_folders'), children: [
          for (final f in folders)
            IosRow(
              title: f.label,
              value: '${f.files.length}',
              leading: const IosIconTile(CupertinoIcons.folder_fill, muted: true),
              chevron: true,
              onTap: () => navigations.pushLocalMusicScreen(_homeId, f.path),
            ),
        ]),
      ]);
    },
  );
}
