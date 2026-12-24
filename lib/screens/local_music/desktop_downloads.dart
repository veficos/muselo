import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../components/common/text.dart';
import '../../components/ios/ios_states.dart';
import '../../components/glass/chrome_inset.dart';
import '../../core/cloud/downloads.dart';
import '../../core/cloud/uploads.dart';
import '../downloads/index.dart' show uploadStatusText;
import '../../core/desktop_music_dirs.dart';
import '../../core/local_music.dart';
import '../../utils/portable_storage.dart' show portableLayout;
import '../../desktop/shell/controls.dart' show DesktopButton, DesktopIconButton;
import '../../desktop/song_table.dart';
import '../../lang/i18n.dart';
import '../../models/types.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/common.dart' show sizeFormate;
import '../cloud_drive/actions.dart' show cloudErrorText;

/// 下载目录（设置的下载目录与应用内的 cloud_downloads）：本地音乐「下载」分页据此筛出已下载的歌曲。
Future<List<String>> desktopDownloadRoots() async => [
  await desktopDownloadDirectory(),
  '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}cloud_downloads',
  // Windows 绿色版之前的默认下载目录（音乐\Muselo）
  if (portableLayout != null) await legacyDesktopDownloadDirectory(),
];

String _norm(String path) {
  var p = path.replaceAll('\\', '/');
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  return Platform.isWindows || Platform.isMacOS ? p.toLowerCase() : p;
}

/// [song] 的文件是否在某个下载目录里。
bool isDownloadedSong(MusicInfo song, List<String> roots) {
  final path = song.meta['filePath']?.toString();
  if (path == null || path.isEmpty) return false;
  final p = _norm(path);
  return roots.any((r) => isSameOrInside(p, _norm(r)));
}

/// 在文件管理器中显示文件（Windows 选中该文件，其他平台打开所在文件夹）。
Future<void> revealDesktopFile(String path) async {
  if (Platform.isWindows) {
    await Process.start('explorer.exe', ['/select,', path], mode: ProcessStartMode.detached);
    return;
  }
  await launchUrl(Uri.file(File(path).parent.path));
}

/// 本地音乐（PC）的「下载」分页：上面是下载任务（进度、取消、重试、移除），
/// 下面是下载目录里已下载的歌曲（双击播放，右键菜单可在文件夹中显示或删除文件）。
class DesktopDownloadsView extends StatefulWidget {
  final List<MusicInfo> downloaded;
  final Future<void> Function(List<MusicInfo> songs, int index) onPlay;
  final Future<void> Function(List<MusicInfo> songs, int index, Rect? anchor) onMenu;

  /// 右键的行属于多行高亮选中时的菜单：收到按显示顺序排列的整组选中。
  final void Function(List<MusicInfo> selection, Rect anchor)? onSelectionMenu;
  const DesktopDownloadsView({super.key, required this.downloaded, required this.onPlay, required this.onMenu, this.onSelectionMenu});

  @override
  State<DesktopDownloadsView> createState() => _DesktopDownloadsViewState();
}

class _DesktopDownloadsViewState extends State<DesktopDownloadsView> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openDir() async {
    final dir = await desktopDownloadDirectory();
    await Directory(dir).create(recursive: true).catchError((_) => Directory(dir));
    await launchUrl(Uri.file(dir));
  }

  Widget _sectionTitle(BuildContext context, String text, [Widget? trailing]) {
    final tokens = context.theme.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(desktopTableInset, 18, desktopTableInset, 8),
      child: Row(children: [
        Expanded(child: MuseloText(text, size: 15, fontWeight: MuseloType.semibold, color: tokens.label, numberOfLines: 1)),
        ?trailing,
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final downloads = CloudDownloads.instance;
    final sort = desktopTrackSortOf('downloads');
    final songs = sort == null ? widget.downloaded : [for (final i in desktopTrackOrder(widget.downloaded, sort)) widget.downloaded[i]];
    final library = LocalMusicLibrary.instance;
    return ValueListenableBuilder<List<DownloadTask>>(
      valueListenable: downloads.tasks,
      builder: (context, tasks, _) => ListenableBuilder(
        listenable: Listenable.merge([downloads.activeCount, ...tasks]),
        builder: (context, _) {
          final active = tasks.where((t) => t.active).length;
          final finished = tasks.length - active;
          return LayoutBuilder(builder: (context, constraints) => DesktopTrackColumnsBuilder(builder: (context) {
            final columns = DesktopTrackColumns.of(constraints.maxWidth - desktopTableInset * 2, table: 'downloads');
            return CustomScrollView(controller: _controller, slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: desktopTableInset),
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    DesktopButton(
                      label: context.t('play_all'),
                      icon: CupertinoIcons.play_fill,
                      primary: true,
                      onTap: songs.isEmpty ? null : () => widget.onPlay(songs, 0),
                    ),
                    DesktopButton(label: context.t('desktop_downloads_open_dir'), icon: CupertinoIcons.folder, onTap: _openDir),
                    DesktopButton(label: context.t('local_music_rescan'), icon: CupertinoIcons.arrow_clockwise, onTap: library.scanning ? null : library.scan),
                  ]),
                ),
              ),
              SliverToBoxAdapter(
                child: _sectionTitle(
                  context,
                  active > 0 ? context.t('downloads_active', {'count': '$active'}) : context.t('desktop_downloads_tasks'),
                  finished == 0 ? null : DesktopButton(label: context.t('desktop_downloads_clear_finished'), icon: CupertinoIcons.clear_circled, onTap: downloads.clearFinished),
                ),
              ),
              if (tasks.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(desktopTableInset, 0, desktopTableInset, 4),
                    child: MuseloText(context.t('desktop_downloads_no_tasks'), size: 13, color: context.theme.tokens.labelSecondary),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: tasks.length,
                  itemBuilder: (context, i) => _TaskRow(key: ValueKey(tasks[i].key), task: tasks[i]),
                ),
              SliverToBoxAdapter(child: _sectionTitle(context, '${context.t('downloads_done')} · ${context.t('local_music_count', {'count': '${songs.length}'})}')),
              if (songs.isEmpty)
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 220,
                    child: IosEmptyState(
                      icon: CupertinoIcons.arrow_down_circle,
                      title: context.t('desktop_downloads_none'),
                      message: context.t('downloads_empty_tip'),
                    ),
                  ),
                )
              else ...[
                SliverToBoxAdapter(
                  child: DesktopTrackHeader(
                    columns: columns,
                    sort: sort,
                    onSort: (s) => setState(() => setDesktopTrackSort('downloads', s)),
                  ),
                ),
                SliverFixedExtentList.builder(
                  itemExtent: desktopTrackRowHeight,
                  itemCount: songs.length,
                  itemBuilder: (context, i) => DesktopTrackRow(
                    key: ValueKey(songs[i].id),
                    item: songs[i],
                    index: i,
                    columns: columns,
                    selectMode: false,
                    isSelected: false,
                    onActivate: () => widget.onPlay(songs, i),
                    onContextMenu: (anchor) => widget.onMenu(songs, i, anchor),
                    onMore: (anchor) => widget.onMenu(songs, i, anchor),
                    rows: songs,
                    onSelectionContextMenu: widget.onSelectionMenu,
                  ),
                ),
              ],
              SliverToBoxAdapter(child: SizedBox(height: 16 + ChromeInset.bottomOf(context))),
            ]);
          }));
        },
      ),
    );
  }
}

/// 一个下载任务：歌名、歌手、进度条与状态，右侧为取消 / 重试 / 在文件夹中显示 / 移除。
class _TaskRow extends StatelessWidget {
  final DownloadTask task;
  const _TaskRow({super.key, required this.task});

  String _status(BuildContext context) => switch (task.status) {
    DownloadStatus.waiting => context.t('downloads_waiting'),
    DownloadStatus.downloading => task.total > 0
        ? '${sizeFormate(task.received)} / ${sizeFormate(task.total)}'
        : sizeFormate(task.received),
    DownloadStatus.done => context.t('downloads_done'),
    DownloadStatus.failed => '${context.t('downloads_failed')} · ${cloudErrorText(task.error ?? '')}',
    DownloadStatus.canceled => context.t('downloads_canceled'),
  };

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    final failed = task.status == DownloadStatus.failed;
    final progress = task.status == DownloadStatus.done ? 1.0 : task.progress;
    return ListenableBuilder(
      listenable: task,
      builder: (context, _) => Container(
        height: 54,
        padding: const EdgeInsets.symmetric(horizontal: desktopTableInset),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tokens.separator, width: 0.5))),
        child: Row(children: [
          Icon(
            switch (task.status) {
              DownloadStatus.done => CupertinoIcons.checkmark_circle_fill,
              DownloadStatus.failed => CupertinoIcons.exclamationmark_circle_fill,
              DownloadStatus.canceled => CupertinoIcons.xmark_circle,
              _ => CupertinoIcons.arrow_down_circle,
            },
            size: 18,
            color: failed ? tokens.destructive : task.status == DownloadStatus.done ? tokens.accent : tokens.labelSecondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              MuseloText(
                task.singer.isEmpty ? task.name : '${task.name} - ${task.singer}',
                size: 13,
                color: tokens.label,
                numberOfLines: 1,
              ),
              const SizedBox(height: 5),
              Row(children: [
                if (task.active)
                  Container(
                    width: 160,
                    height: 4,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(color: tokens.separator, borderRadius: BorderRadius.circular(2)),
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress ?? (task.status == DownloadStatus.downloading ? 0.08 : 0),
                      child: Container(decoration: BoxDecoration(color: tokens.accent, borderRadius: BorderRadius.circular(2))),
                    ),
                  ),
                Flexible(
                  child: MuseloText(_status(context), size: 11, color: failed ? tokens.destructive : tokens.labelSecondary, numberOfLines: 1),
                ),
              ]),
            ]),
          ),
          if (task.active)
            DesktopIconButton(
              label: context.t('downloads_cancel'),
              onTap: () => CloudDownloads.instance.cancel(task),
              child: Icon(CupertinoIcons.stop_circle, size: 17, color: tokens.labelSecondary),
            ),
          if (failed || task.status == DownloadStatus.canceled)
            DesktopIconButton(
              label: context.t('downloads_retry'),
              onTap: () => CloudDownloads.instance.retry(task),
              child: Icon(CupertinoIcons.arrow_clockwise, size: 17, color: tokens.labelSecondary),
            ),
          if (task.status == DownloadStatus.done && task.path != null)
            DesktopIconButton(
              label: context.t('desktop_show_in_folder'),
              onTap: () => unawaited(revealDesktopFile(task.path!)),
              child: Icon(CupertinoIcons.folder, size: 17, color: tokens.labelSecondary),
            ),
          if (task.finished)
            DesktopIconButton(
              label: context.t('downloads_remove'),
              onTap: () => CloudDownloads.instance.remove(task),
              child: Icon(CupertinoIcons.xmark, size: 15, color: tokens.labelSecondary),
            ),
        ]),
      ),
    );
  }
}

/// 本地音乐（PC）的「上传」分页：上传到网盘的任务（还没下载的歌曲先下载再上传），可重试与移除。
/// 在歌曲右键菜单或多行选中菜单里选「上传到网盘」加入。
class DesktopUploadsView extends StatelessWidget {
  const DesktopUploadsView({super.key});

  @override
  Widget build(BuildContext context) {
    final uploads = CloudUploads.instance;
    final tokens = context.theme.tokens;
    return ValueListenableBuilder<List<UploadTask>>(
      valueListenable: uploads.tasks,
      builder: (context, tasks, _) => ListenableBuilder(
        listenable: Listenable.merge([uploads.activeCount, ...tasks]),
        builder: (context, _) {
          final active = tasks.where((t) => t.active).length;
          final finished = tasks.length - active;
          return CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(desktopTableInset, 4, desktopTableInset, 8),
                child: Row(children: [
                  Expanded(
                    child: MuseloText(
                      active > 0 ? context.t('uploads_active', {'count': '$active'}) : context.t('desktop_uploads_tasks'),
                      size: 15,
                      fontWeight: MuseloType.semibold,
                      color: tokens.label,
                      numberOfLines: 1,
                    ),
                  ),
                  if (finished > 0)
                    DesktopButton(label: context.t('desktop_downloads_clear_finished'), icon: CupertinoIcons.clear_circled, onTap: uploads.clearFinished),
                ]),
              ),
            ),
            if (tasks.isEmpty)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 260,
                  child: IosEmptyState(
                    icon: CupertinoIcons.cloud_upload,
                    title: context.t('uploads_empty'),
                    message: context.t('uploads_empty_tip'),
                  ),
                ),
              )
            else
              SliverList.builder(
                itemCount: tasks.length,
                itemBuilder: (context, i) => _UploadRow(key: ValueKey(tasks[i].key), task: tasks[i]),
              ),
            SliverToBoxAdapter(child: SizedBox(height: 16 + ChromeInset.bottomOf(context))),
          ]);
        },
      ),
    );
  }
}

/// 一个上传任务：歌名、歌手、状态（下载进度 / 上传位置），右侧为重试 / 移除。
class _UploadRow extends StatelessWidget {
  final UploadTask task;
  const _UploadRow({super.key, required this.task});

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    return ListenableBuilder(
      listenable: task,
      builder: (context, _) {
        final status = task.status;
        final failed = status == UploadStatus.failed;
        final ok = status == UploadStatus.done || status == UploadStatus.exists;
        final progress = status == UploadStatus.downloading ? task.downloadProgress : null;
        return Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: desktopTableInset),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tokens.separator, width: 0.5))),
          child: Row(children: [
            Icon(
              failed
                  ? CupertinoIcons.exclamationmark_circle_fill
                  : ok
                      ? CupertinoIcons.checkmark_circle_fill
                      : status == UploadStatus.downloading
                          ? CupertinoIcons.arrow_down_circle
                          : CupertinoIcons.cloud_upload,
              size: 18,
              color: failed ? tokens.destructive : ok ? tokens.accent : tokens.labelSecondary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                MuseloText(task.singer.isEmpty ? task.name : '${task.name} - ${task.singer}', size: 13, color: tokens.label, numberOfLines: 1),
                const SizedBox(height: 5),
                Row(children: [
                  if (task.active)
                    Container(
                      width: 160,
                      height: 4,
                      margin: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(color: tokens.separator, borderRadius: BorderRadius.circular(2)),
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: progress ?? (status == UploadStatus.waiting ? 0 : 0.08),
                        child: Container(decoration: BoxDecoration(color: tokens.accent, borderRadius: BorderRadius.circular(2))),
                      ),
                    ),
                  Flexible(
                    child: MuseloText(uploadStatusText(context, task), size: 11, color: failed ? tokens.destructive : tokens.labelSecondary, numberOfLines: 1),
                  ),
                ]),
              ]),
            ),
            if (failed)
              DesktopIconButton(
                label: context.t('downloads_retry'),
                onTap: () => CloudUploads.instance.retry(task),
                child: Icon(CupertinoIcons.arrow_clockwise, size: 17, color: tokens.labelSecondary),
              ),
            if (task.finished)
              DesktopIconButton(
                label: context.t('downloads_remove'),
                onTap: () => CloudUploads.instance.remove(task),
                child: Icon(CupertinoIcons.xmark, size: 15, color: tokens.labelSecondary),
              ),
          ]),
        );
      },
    );
  }
}
