import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_states.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/music_add_modal/index.dart';
import '../../components/music_multi_add_modal/index.dart';
import '../../components/page_content.dart';
import '../../core/local_music.dart';
import '../../core/player/play_queue.dart';
import '../../core/share.dart' show shareMusicInfo;
import '../../lang/i18n.dart';
import '../../models/types.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/log.dart';
import '../../utils/tools.dart' show showFailureAlert;
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../cloud_drive/actions.dart' show handleUploadLocalSong, handleUploadSongs;
import 'desktop.dart';
import 'desktop_downloads.dart' show revealDesktopFile;
import '../../components/song_file_actions.dart' show handleSongFileAction;
import '../../core/song_file_ops.dart' show canRenameLocalFile, canRenameLocalTitle;
import '../home/components/bottom_chrome.dart' show FloatingMiniPlayerOverlay, floatingMiniPlayerInset;

/// 手机端每张分组卡片的歌曲数。列表按卡片懒加载，几千首歌也只会构建屏幕内的几张卡片。
const _chunk = 40;

/// 本地音乐歌曲列表页：[folderPath] 为 null 时列出全部歌曲，否则只列该文件夹中的歌曲。
///
/// 手机端是分组卡片列表，轻点把整个列表作为临时播放列表播放，「…」打开操作表；
/// PC 端交给 [DesktopLocalMusicView] 渲染歌曲表格。菜单支持稍后播放、添加到歌单、上传到网盘等。
class LocalMusicScreen extends StatefulWidget {
  final String componentId;

  /// 文件夹绝对路径；null 表示全部歌曲。文件夹已不在曲库中时显示为空列表。
  final String? folderPath;
  const LocalMusicScreen({super.key, required this.componentId, this.folderPath});
  @override
  State<LocalMusicScreen> createState() => _LocalMusicScreenState();
}

class _LocalMusicScreenState extends State<LocalMusicScreen> {
  final _library = LocalMusicLibrary.instance;
  final _addKey = GlobalKey<MusicAddModalState>();
  final _multiAddKey = GlobalKey<MusicMultiAddModalState>();

  @override
  void initState() {
    super.initState();
    _library.ensureLoaded();
    if (isDesktopPlatform && widget.folderPath == null) desktopLocalMusicOpen.value = true;
  }

  @override
  void dispose() {
    // dispose 发生在退出转场之后，此时可能已打开了新的本地音乐页，因此以路由状态为准而不是直接置 false。
    if (isDesktopPlatform && widget.folderPath == null) desktopLocalMusicOpen.value = navigations.localMusicScreenActive;
    super.dispose();
  }

  LocalMusicFolder? get _folder {
    final path = widget.folderPath;
    if (path == null) return null;
    for (final f in _library.folders) {
      if (f.path == path) return f;
    }
    return null;
  }

  String get _listId => 'local__${widget.folderPath ?? 'all'}';

  Future<void> _play(List<MusicInfo> songs, int index) async {
    if (songs.isEmpty) return;
    await playWholeList(songs, index, key: _listId);
  }

  Future<void> _menu(List<MusicInfo> songs, int index, [Rect? anchor, bool downloaded = false]) async {
    final song = songs[index];
    final renameTitle = canRenameLocalTitle(song), renameFile = canRenameLocalFile(song);
    final int? r;
    if (isDesktopPlatform) {
      r = await showDesktopLocalSongMenu(context, anchor, downloaded: downloaded, renameTitle: renameTitle, renameFile: renameFile);
    } else {
      // 操作表按显示顺序返回下标，重命名两项可能不显示，这里换算回与 PC 菜单一致的序号。
      final codes = [0, 1, 2, 3, 4, if (renameTitle) 7, if (renameFile) 8];
      final i = await showIosActionSheet(context: context, title: song.name, message: song.meta['filePath']?.toString() ?? '', actions: [
        IosAlertAction(i18n.t('play')),
        IosAlertAction(i18n.t('play_later')),
        IosAlertAction(i18n.t('add_to')),
        IosAlertAction(i18n.t('cloud_upload_song')),
        IosAlertAction(i18n.t('copy_name')),
        if (renameTitle) IosAlertAction(i18n.t('song_rename_title')),
        if (renameFile) IosAlertAction(i18n.t('song_rename_file')),
        IosAlertAction(i18n.t('cancel'), cancel: true),
      ]);
      r = i != null && i >= 0 && i < codes.length ? codes[i] : null;
    }
    if (!mounted) return;
    switch (r) {
      case 0:
        // 菜单「播放」只播这一首，不像轻点行那样替换为整个列表。
        await playSingle(song);
      case 1:
        await playLater([song]);
      case 2:
        _addKey.currentState?.show(MusicAddSelectInfo(musicInfo: song, listId: _listId, isMove: false));
      case 3:
        if (mounted) await handleUploadLocalSong(context, song);
      case 4:
        await shareMusicInfo(song);
      case 5:
        final path = song.meta['filePath']?.toString();
        if (path != null) await revealDesktopFile(path);
      case 6:
        if (mounted) await _deleteFiles([song]);
      case 7:
        await handleSongFileAction(context, 'renameTitle', song);
      case 8:
        await handleSongFileAction(context, 'renameFile', song);
    }
  }

  /// PC 多选批量菜单的处理：稍后播放、添加到、上传到网盘；在「下载」分页（[downloaded]）还可批量删除文件。
  Future<void> _selectionMenu(List<MusicInfo> selection, Rect anchor, bool downloaded) async {
    if (selection.isEmpty) return;
    final r = await showDesktopLocalSelectionMenu(context, anchor, downloaded: downloaded);
    switch (r) {
      case 1:
        await playLater(selection);
      case 2:
        _multiAddKey.currentState?.show(MusicMultiAddSelectInfo(selectedList: selection, listId: _listId));
      case 3:
        if (mounted) await handleUploadSongs(context, selection);
      case 6:
        if (mounted) await _deleteFiles(selection);
    }
  }

  /// 删除歌曲文件及同名 .lrc 歌词，完成后触发重新扫描。
  /// 无论几首都只确认一次；删除失败的文件写日志，最后汇总弹一次失败提示。
  Future<void> _deleteFiles(List<MusicInfo> songs) async {
    final paths = [
      for (final song in songs)
        if ((song.meta['filePath']?.toString() ?? '').isNotEmpty) song.meta['filePath'].toString(),
    ];
    if (paths.isEmpty) return;
    final r = await showIosAlert(
      context: context,
      title: i18n.t('desktop_downloads_delete_file'),
      message: songs.length == 1
          ? i18n.t('desktop_downloads_delete_confirm', {'name': songs.first.name})
          : i18n.t('desktop_downloads_delete_multi_confirm', {'num': paths.length}),
      actions: [
        IosAlertAction(i18n.t('cancel'), cancel: true),
        IosAlertAction(i18n.t('desktop_downloads_delete_file'), destructive: true),
      ],
    );
    if (r != 1) return;
    var failed = false;
    for (final path in paths) {
      try {
        await File(path).delete();
        final dot = path.lastIndexOf('.');
        final lrc = File('${dot > 0 ? path.substring(0, dot) : path}.lrc');
        if (await lrc.exists()) await lrc.delete();
      } on FileSystemException catch (e) {
        // 系统错误信息对用户没有意义：原文只写日志，界面上给出通用的失败原因说明。
        log.error('delete local file ($path) failed: ${e.message}');
        failed = true;
      }
    }
    if (failed && mounted) await showFailureAlert(i18n.t('desktop_downloads_delete_failed'), message: i18n.t('desktop_downloads_delete_failed_tip'), context: context);
    unawaited(_library.scan());
  }

  static String _subtitle(MusicInfo m) => [
    if (m.singer.isNotEmpty) m.singer,
    if ('${m.meta['albumName'] ?? ''}'.isNotEmpty) '${m.meta['albumName']}',
    if ('${m['interval'] ?? ''}'.isNotEmpty && m['interval'] != '00:00') '${m['interval']}',
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    // 与网盘浏览页一致的 edge-to-edge 布局：列表延伸到屏幕底边，上面叠浮动迷你播放器。
    return PageContent(
      bottomSafeArea: false,
      child: Stack(children: [
        FloatingMiniPlayerOverlay(child: ListenableBuilder(
          listenable: _library,
          builder: (context, _) {
            final folder = _folder;
            final missing = widget.folderPath != null && folder == null;
            final songs = missing ? const <MusicInfo>[] : _library.songs(folder);
            final title = folder?.label ?? context.t(isDesktopPlatform ? 'local_music_nav' : 'local_music_all');
            if (isDesktopPlatform) {
              return DesktopLocalMusicView(title: title, songs: songs, missing: missing, onPlay: _play, onMenu: _menu, onSelectionMenu: _selectionMenu);
            }
            final chunks = (songs.length + _chunk - 1) ~/ _chunk;
            Widget body;
            if (!_library.loaded || (_library.scanning && songs.isEmpty)) {
              body = const IosLoadingView();
            } else if (songs.isEmpty) {
              body = IosEmptyState(icon: CupertinoIcons.music_note, title: context.t('local_music_empty'), message: context.t('local_music_tip'));
            } else {
              body = ListView.builder(
                padding: EdgeInsets.only(top: scaleSizeH(8), bottom: scaleSizeH(40) + floatingMiniPlayerInset(context)),
                itemCount: chunks + 1,
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return IosSection(
                      footer: _library.pendingMetadata > 0 ? context.t('local_music_reading', {'count': '${_library.pendingMetadata}'}) : null,
                      children: [
                        IosRow(
                          title: context.t('cloud_play_all', {'count': songs.length}),
                          leading: const IosIconTile(CupertinoIcons.play_fill),
                          onTap: () => _play(songs, 0),
                        ),
                      ],
                    );
                  }
                  final start = (i - 1) * _chunk;
                  final end = start + _chunk > songs.length ? songs.length : start + _chunk;
                  return IosSection(
                    margin: EdgeInsets.only(bottom: scaleSizeH(i == chunks ? 22 : 10)),
                    children: [
                      for (var j = start; j < end; j++)
                        IosRow(
                          key: ValueKey(songs[j].id),
                          title: songs[j].name,
                          subtitle: _subtitle(songs[j]),
                          leading: const IosIconTile(CupertinoIcons.music_note, muted: true),
                          trailing: Semantics(
                            button: true,
                            label: context.t('list_more'),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _menu(songs, j),
                              child: SizedBox.square(
                                dimension: IosMetrics.touchTarget,
                                child: Icon(CupertinoIcons.ellipsis_circle, size: scaleSizeW(20), color: IosColors.secondaryLabel(theme)),
                              ),
                            ),
                          ),
                          onTap: () => _play(songs, j),
                        ),
                    ],
                  );
                },
              );
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              IosNavBar(title: title, onBack: () => navigations.pop(widget.componentId), busy: _library.scanning),
              Expanded(child: body),
            ]);
          },
        )),
        MusicAddModal(key: _addKey),
        MusicMultiAddModal(key: _multiAddKey),
      ]),
    );
  }
}
