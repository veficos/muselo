import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/text.dart';
import '../../components/ios/ios_pull_down_menu.dart';
import '../../components/ios/ios_states.dart';
import '../../components/common/keyed_rows.dart';
import '../../components/glass/chrome_inset.dart';
import '../../config/constant.dart' show ComponentIds;
import '../../core/local_music.dart';
import '../../desktop/shell/controls.dart' show DesktopButton, DesktopSegmented;
import '../../desktop/shell/settings_window.dart' show openDesktopSettings;
import '../../desktop/song_table.dart';
import '../../lang/i18n.dart';
import '../../models/types.dart';
import '../../navigation/navigation.dart' show localMusicScreenActive, showLocalMusicScreen;
import '../../store/common/state.dart' show commonState;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import 'desktop_downloads.dart';

/// PC 本地音乐页：标题、歌曲数、分页切换（全部 / 下载 / 上传）与工具栏，下方是与歌单页相同的歌曲表格。
///
/// 双击或回车把整个（排序后的）列表作为临时播放列表播放；右键或「…」打开歌曲菜单。
/// 「管理文件夹」打开设置窗口的「本地音乐」分页。
class DesktopLocalMusicView extends StatefulWidget {
  final String title;
  final List<MusicInfo> songs;
  final bool missing;
  final Future<void> Function(List<MusicInfo> songs, int index) onPlay;
  /// 打开单曲菜单；[downloaded] 为 true 表示来自「下载」分页，菜单需额外提供「在文件夹中显示」和「删除文件」。
  final Future<void> Function(List<MusicInfo> songs, int index, Rect? anchor, bool downloaded) onMenu;

  /// 右键点在多选高亮行上时的批量菜单；[selection] 按显示顺序排列，[downloaded] 含义同 [onMenu]。
  final Future<void> Function(List<MusicInfo> selection, Rect anchor, bool downloaded)? onSelectionMenu;
  const DesktopLocalMusicView({
    super.key,
    required this.title,
    required this.songs,
    required this.missing,
    required this.onPlay,
    required this.onMenu,
    this.onSelectionMenu,
  });

  @override
  State<DesktopLocalMusicView> createState() => _DesktopLocalMusicViewState();
}

/// 本地音乐页是否在路由栈顶附近打开；侧边栏据此高亮「本地音乐」并避免重复推入。
final ValueNotifier<bool> desktopLocalMusicOpen = ValueNotifier(false);

/// 本地音乐页的分页：全部歌曲、下载（任务与已下载歌曲）、上传（网盘上传任务）。
enum DesktopLocalTab { songs, downloads, uploads }

/// 当前分页；页面关闭后仍保留，下次打开回到同一分页。
final ValueNotifier<DesktopLocalTab> desktopLocalTab = ValueNotifier(DesktopLocalTab.songs);

/// 打开（或回到）本地音乐页，[tab] 非空时同时切到该分页；页面出栈后返回。
/// 收藏页顶栏的「本地音乐」「下载」「上传」按钮共用此函数——PC 上下载与上传只在这一页管理。
Future<void> openDesktopLocalMusic([DesktopLocalTab? tab]) async {
  if (tab != null) desktopLocalTab.value = tab;
  // 高亮随路由出栈立即取消，而不是等页面 dispose：dispose 要等退出转场结束，
  // 那段时间侧边栏会错误地显示「本地音乐」仍被选中。
  desktopLocalMusicOpen.value = true;
  try {
    await showLocalMusicScreen(commonState.componentIds[ComponentIds.home]);
  } finally {
    desktopLocalMusicOpen.value = localMusicScreenActive;
  }
}

class _DesktopLocalMusicViewState extends State<DesktopLocalMusicView> {
  static const _sortKey = 'local';
  final _controller = ScrollController();
  List<String> _downloadRoots = const [];

  @override
  void initState() {
    super.initState();
    desktopLocalTab.addListener(_rebuild);
    unawaited(_loadRoots());
  }

  @override
  void didUpdateWidget(DesktopLocalMusicView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 列表变化通常意味着重新扫描过，下载目录可能已改，需重新读取。
    if (!identical(oldWidget.songs, widget.songs)) unawaited(_loadRoots());
  }

  void _rebuild() => setState(() {});

  Future<void> _loadRoots() async {
    final roots = await desktopDownloadRoots();
    if (!mounted || roots.join('\n') == _downloadRoots.join('\n')) return;
    setState(() => _downloadRoots = roots);
  }

  @override
  void dispose() {
    desktopLocalTab.removeListener(_rebuild);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    final library = LocalMusicLibrary.instance;
    final songs = widget.songs;
    final status = library.pendingMetadata > 0
        ? context.t('local_music_reading', {'count': '${library.pendingMetadata}'})
        : context.t('local_music_count', {'count': '${songs.length}'});
    final tab = desktopLocalTab.value;
    final sort = desktopTrackSortOf(_sortKey);
    final sorted = sort == null ? songs : [for (final i in desktopTrackOrder(songs, sort)) songs[i]];
    final downloaded = [for (final s in songs) if (isDownloadedSong(s, _downloadRoots)) s];
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(desktopTableInset, 18, desktopTableInset, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Flexible(
            child: Semantics(
              header: true,
              child: MuseloText(widget.title, size: MuseloType.ptDisplay, fontWeight: MuseloType.bold, color: tokens.label, numberOfLines: 1),
            ),
          ),
          if (library.scanning)
            Padding(padding: const EdgeInsets.only(left: 10), child: CupertinoActivityIndicator(radius: 7, color: tokens.labelSecondary)),
        ]),
        const SizedBox(height: 4),
        MuseloText(library.scanning ? context.t('local_music_scanning') : status, size: 13, color: tokens.labelSecondary),
        const SizedBox(height: 14),
        DesktopSegmented<DesktopLocalTab>(
          values: DesktopLocalTab.values,
          selected: tab,
          labelOf: (t) => switch (t) {
            DesktopLocalTab.songs => context.t('local_music_all'),
            DesktopLocalTab.downloads => context.t('downloads_title'),
            DesktopLocalTab.uploads => context.t('uploads_tab'),
          },
          onChanged: (t) => desktopLocalTab.value = t,
        ),
        if (tab == DesktopLocalTab.songs) const SizedBox(height: 14),
        if (tab == DesktopLocalTab.songs) Wrap(spacing: 8, runSpacing: 8, children: [
          DesktopButton(
            label: context.t('play_all'),
            icon: CupertinoIcons.play_fill,
            primary: true,
            onTap: songs.isEmpty ? null : () => widget.onPlay(sorted, 0),
          ),
          DesktopButton(label: context.t('local_music_rescan'), icon: CupertinoIcons.arrow_clockwise, onTap: library.scanning ? null : library.scan),
          DesktopButton(label: context.t('local_music_manage_folders'), icon: CupertinoIcons.folder, onTap: () => openDesktopSettings('local')),
        ]),
      ]),
    );

    final selectionMenu = widget.onSelectionMenu;
    Widget body;
    if (tab == DesktopLocalTab.uploads) {
      body = const DesktopUploadsView();
    } else if (tab == DesktopLocalTab.downloads) {
      body = DesktopDownloadsView(
        downloaded: downloaded,
        onPlay: widget.onPlay,
        onMenu: (songs, i, anchor) => widget.onMenu(songs, i, anchor, true),
        onSelectionMenu: selectionMenu == null ? null : (selection, anchor) => selectionMenu(selection, anchor, true),
      );
    } else if (!library.loaded || (library.scanning && songs.isEmpty)) {
      body = const IosLoadingView();
    } else if (songs.isEmpty) {
      body = Padding(
        padding: EdgeInsets.only(bottom: ChromeInset.bottomOf(context)),
        child: IosEmptyState(
          icon: CupertinoIcons.music_note,
          title: context.t('local_music_empty'),
          message: context.t(widget.missing ? 'local_music_tip' : 'local_music_empty_desktop_tip'),
        ),
      );
    } else {
      final songs = sorted;
      body = LayoutBuilder(builder: (context, constraints) => DesktopTrackColumnsBuilder(builder: (context) {
        final columns = DesktopTrackColumns.of(constraints.maxWidth - desktopTableInset * 2, table: 'local');
        return Column(children: [
          DesktopTrackHeader(
            columns: columns,
            sort: sort,
            onSort: (s) => setState(() => setDesktopTrackSort(_sortKey, s)),
          ),
          Expanded(
            child: KeyedRowsListView(
                padding: EdgeInsets.only(top: 4, bottom: ChromeInset.bottomOf(context)),
                controller: _controller,
                rowKeys: [for (final s in songs) s.id],
                extent: desktopTrackRowHeight,
                itemBuilder: (context, i) => KeyedSubtree(
                  key: ValueKey(songs[i].id),
                  child: DesktopTrackRow(
                    item: songs[i],
                    index: i,
                    columns: columns,
                    selectMode: false,
                    isSelected: false,
                    onActivate: () => widget.onPlay(songs, i),
                    onContextMenu: (anchor) => widget.onMenu(songs, i, anchor, false),
                    onMore: (anchor) => widget.onMenu(songs, i, anchor, false),
                    rows: songs,
                    onSelectionContextMenu: selectionMenu == null ? null : (selection, anchor) => selectionMenu(selection, anchor, false),
                  ),
                ),
              ),
          ),
        ]);
      }));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [header, Expanded(child: body)]);
  }
}

/// PC 单曲下拉菜单，返回所选项序号（未选为 null）；序号与手机端操作表一致：
/// 0 播放、1 稍后播放、2 添加到、3 上传到网盘、4 复制歌名；[renameTitle] / [renameFile] 时追加 7 重命名歌名、
/// 8 重命名文件；[downloaded] 时追加 5 在文件夹中显示、6 删除文件。
Future<int?> showDesktopLocalSongMenu(
  BuildContext context,
  Rect? anchor, {
  bool downloaded = false,
  bool renameTitle = false,
  bool renameFile = false,
}) => showIosPullDownMenu<int>(
  context: context,
  anchor: anchor,
  sections: [
    IosMenuSection([
      IosMenuItem(0, i18n.t('play'), icon: CupertinoIcons.play),
      IosMenuItem(1, i18n.t('play_later'), icon: CupertinoIcons.text_insert),
    ]),
    IosMenuSection([
      IosMenuItem(2, i18n.t('add_to'), icon: CupertinoIcons.text_badge_plus),
      IosMenuItem(3, i18n.t('cloud_upload_song'), icon: CupertinoIcons.cloud_upload),
      IosMenuItem(4, i18n.t('copy_name'), icon: CupertinoIcons.doc_on_doc),
    ]),
    if (renameTitle || renameFile)
      IosMenuSection([
        if (renameTitle) IosMenuItem(7, i18n.t('song_rename_title'), icon: CupertinoIcons.pencil),
        if (renameFile) IosMenuItem(8, i18n.t('song_rename_file'), icon: CupertinoIcons.doc_text),
      ]),
    if (downloaded)
      IosMenuSection([
        IosMenuItem(5, i18n.t('desktop_show_in_folder'), icon: CupertinoIcons.folder),
        IosMenuItem(6, i18n.t('desktop_downloads_delete_file'), icon: CupertinoIcons.trash, destructive: true),
      ]),
  ],
);

/// PC 多选批量菜单，只列可批量执行的操作，序号与 [showDesktopLocalSongMenu] 相同：
/// 1 稍后播放、2 添加到、3 上传到网盘；[downloaded] 时追加 6 删除文件。
Future<int?> showDesktopLocalSelectionMenu(BuildContext context, Rect? anchor, {bool downloaded = false}) => showIosPullDownMenu<int>(
  context: context,
  anchor: anchor,
  sections: [
    IosMenuSection([
      IosMenuItem(1, i18n.t('play_later'), icon: CupertinoIcons.text_insert),
      IosMenuItem(2, i18n.t('add_to'), icon: CupertinoIcons.text_badge_plus),
      IosMenuItem(3, i18n.t('cloud_upload_selected'), icon: CupertinoIcons.cloud_upload),
    ]),
    if (downloaded)
      IosMenuSection([
        IosMenuItem(6, i18n.t('desktop_downloads_delete_file'), icon: CupertinoIcons.trash, destructive: true),
      ]),
  ],
);
