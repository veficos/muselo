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
import '../../config/constant.dart' show ListIds;
import '../../core/list.dart' show setTempList;
import '../../core/local_music.dart';
import '../../core/player/player.dart' show playList;
import '../../core/player/temp_play_list.dart' show addTempPlayList;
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
import '../home/components/bottom_chrome.dart' show FloatingMiniPlayerOverlay, floatingMiniPlayerInset;

/// 每张分组卡片里的歌曲数：列表按卡片懒加载，几千首歌也只构建屏幕上的几张卡片
const _chunk = 40;

/// 本地音乐歌曲列表：全部歌曲（按歌名排序）或某个文件夹中的歌曲（按文件名）。
/// 轻点播放（整个列表作为临时播放列表），PC 上为歌曲表格（desktop.dart），更多菜单可稍后播放、添加到歌单或上传到已登录的网盘。
class LocalMusicScreen extends StatefulWidget {
  final String componentId;

  /// 文件夹绝对路径；为 null 时列出全部歌曲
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
    // 页面在退出转场结束后才释放：这时可能已经又打开了新的本地音乐页，以路由为准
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
    await setTempList(_listId, songs);
    await playList(ListIds.temp, index);
  }

  Future<void> _menu(List<MusicInfo> songs, int index, [Rect? anchor, bool downloaded = false]) async {
    final song = songs[index];
    final r = isDesktopPlatform ? await showDesktopLocalSongMenu(context, anchor, downloaded: downloaded) : await showIosActionSheet(context: context, title: song.name, message: song.meta['filePath']?.toString() ?? '', actions: [
      IosAlertAction(i18n.t('play')),
      IosAlertAction(i18n.t('play_later')),
      IosAlertAction(i18n.t('add_to')),
      IosAlertAction(i18n.t('cloud_upload_song')),
      IosAlertAction(i18n.t('copy_name')),
      IosAlertAction(i18n.t('cancel'), cancel: true),
    ]);
    switch (r) {
      case 0:
        await _play(songs, index);
      case 1:
        addTempPlayList([
          {'listId': '', 'musicInfo': song},
        ]);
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
    }
  }

  /// PC：右键多行高亮选中时的菜单，作用于整组选中：稍后播放、添加到、上传到网盘；
  /// 「下载」分页（[downloaded]）还可以一起删除文件。
  Future<void> _selectionMenu(List<MusicInfo> selection, Rect anchor, bool downloaded) async {
    if (selection.isEmpty) return;
    final r = await showDesktopLocalSelectionMenu(context, anchor, downloaded: downloaded);
    switch (r) {
      case 1:
        addTempPlayList([
          for (final s in selection) {'listId': '', 'musicInfo': s},
        ]);
      case 2:
        _multiAddKey.currentState?.show(MusicMultiAddSelectInfo(selectedList: selection, listId: _listId));
      case 3:
        if (mounted) await handleUploadSongs(context, selection);
      case 6:
        if (mounted) await _deleteFiles(selection);
    }
  }

  /// 删除已下载的歌曲文件（连同同名 .lrc 歌词），然后重新扫描。多首时确认一次，删不掉的汇总提示一次。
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
        // 系统给的错误信息用户看不懂：写日志，警告框说明没删掉、可能的原因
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
    // 与网盘浏览页一样 edge-to-edge：列表滚到屏幕底边，底部叠浮动迷你播放器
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
