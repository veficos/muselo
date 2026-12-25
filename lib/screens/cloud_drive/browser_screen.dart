import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/text.dart';
import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_pull_down_menu.dart';
import '../../components/ios/ios_states.dart';
import '../../components/ios/ios_text_prompt.dart';
import '../../components/ios/ios_theme.dart';
import '../../core/cloud/accounts.dart';
import '../../core/cloud/drive.dart';
import '../../core/cloud/library.dart';
import '../../core/cloud/models.dart';
import '../../core/cloud/providers.dart';
import '../../core/player/play_queue.dart';
import '../../desktop/song_table.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../theme/theme.dart';
import '../../utils/legacy_json.dart';
import '../../utils/common.dart' show formatPlayTime2;
import '../../utils/log.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../../models/types.dart';
import '../home/views/setting/settings/backup/actions.dart' show buildListBackupData, importListBackupData;
import 'actions.dart';

/// 网盘文件夹浏览页：进入子文件夹、播放或下载歌曲、把文件夹导入为歌单。
///
/// [folderId] 为空时是账号根目录页，额外提供账号操作：歌单备份与恢复、重新登录、重命名和退出登录。
/// 账号被移除时自动返回；登录失效恢复后自动重新加载。桌面端歌曲用多列表格显示。
class CloudBrowser extends StatefulWidget {
  final String componentId;
  final String accountId;
  final String? folderId;
  final String? folderName;
  const CloudBrowser({super.key, required this.componentId, required this.accountId, this.folderId, this.folderName});
  @override
  State<CloudBrowser> createState() => _CloudBrowserState();
}

String _formatSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

class _CloudBrowserState extends State<CloudBrowser> {
  CloudAccount? _account;
  List<CloudFile>? _files;
  String _error = '';
  bool _busy = false;

  bool get _isRoot => widget.folderId == null;

  @override
  void initState() {
    super.initState();
    cloudAccounts.addListener(_onAccounts);
    _load();
  }

  @override
  void dispose() {
    cloudAccounts.removeListener(_onAccounts);
    super.dispose();
  }

  void _onAccounts() {
    if (!mounted) return;
    final a = cloudAccountById(widget.accountId);
    if (a == null) {
      navigations.pop(widget.componentId);
      return;
    }
    final wasExpired = _account?.expired ?? false;
    setState(() => _account = a);
    if (wasExpired && !a.expired) _load();
  }

  CloudDrive? get _drive => _account == null ? null : cloudDriveFor(_account!);

  String get _folderId => widget.folderId ?? _drive?.rootId ?? '';

  Future<void> _load() async {
    await initCloudAccounts();
    final account = cloudAccountById(widget.accountId);
    if (!mounted) return;
    setState(() {
      _account = account;
      _error = '';
    });
    final drive = _drive;
    if (drive == null) return;
    try {
      var files = await drive.list(_folderId);
      if (cloudProviderById(account!.provider)?.media ?? false) {
        // 媒体服务器已按专辑曲目号、歌单顺序或名称排好，只把文件夹提到前面，保持原有顺序。
        files = [...files.where((f) => f.isDir), ...files.where((f) => !f.isDir)];
      } else {
        files.sort((a, b) {
          if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      }
      if (mounted) setState(() => _files = files);
    } catch (error) {
      log.warn('[网盘] 读取文件夹失败：$error');
      if (mounted) setState(() => _error = cloudErrorText(error));
    }
  }

  // 执行需要用户在本页等待结果的操作，期间显示忙碌状态并阻止重复触发。
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      // 导入、备份、恢复是用户在本页等结果的操作，失败用警告框说明并提供重试；原始错误写日志。
      log.warn('[网盘] 操作失败：$error');
      if (mounted) setState(() => _busy = false);
      await showFailureAlert(i18n.t('cloud_action_failed'), message: cloudFailureReason(error), onRetry: mounted ? () => _run(action) : null);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _title => _isRoot ? (_account?.name ?? '') : (widget.folderName ?? '');

  // 媒体服务器的歌曲显示「歌手 · 专辑 · 时长」，普通网盘文件显示大小。
  String _songSubtitle(CloudFile f) {
    final t = f.track;
    if (t == null) return _formatSize(f.size);
    return [
      if (t.artist.isNotEmpty) t.artist,
      if (t.album.isNotEmpty) t.album,
      if (t.duration > 0) formatPlayTime2(t.duration),
    ].join(' · ');
  }

  List<CloudFile> get _songs => (_files ?? const []).where(isCloudAudioFile).toList();

  // 以整列表模式播放 [songs] 中的第 [index] 首；[songs] 默认为整个文件夹，顺序同 [cloudFolderSongs]。
  Future<void> _play(int index, [List<MusicInfo>? songs]) async {
    final account = _account;
    if (account == null) return;
    songs ??= cloudFolderSongs(account, _files ?? const []);
    if (songs.isEmpty) return;
    await playWholeList(songs, index, key: 'cloud__${account.id}__$_folderId');
  }

  // 歌曲行的顺序与 [cloudFolderSongs] 的顺序（普通网盘按文件名排过序）不一定相同，所以按文件 id 找位置再播放。
  Future<void> _playFile(CloudFile file) async {
    final account = _account;
    if (account == null) return;
    final songs = cloudFolderSongs(account, _files ?? const []);
    final idx = songs.indexWhere((m) => cloudMetaOf(m)?['file'] == file.id);
    if (idx >= 0) await _play(idx, songs);
  }

  /// 桌面表格的排序，点表头切换；null 为原始顺序。
  DesktopTrackSort? _sort;

  // 桌面表格的歌曲对象。文件列表不变时必须复用同一批对象：高亮选中按对象身份比较，每次重建都新建会丢失选中状态。
  List<MusicInfo> _tableSongs = const [];
  (CloudAccount, List<CloudFile>?)? _tableSource;

  List<MusicInfo> _desktopSongs(CloudAccount account) {
    final source = _tableSource;
    if (source == null || !identical(source.$1, account) || !identical(source.$2, _files)) {
      _tableSource = (account, _files);
      _tableSongs = cloudFolderSongs(account, _files ?? const []);
    }
    return _tableSongs;
  }

  // 桌面端用与歌单相同的多列表格显示歌曲（可排序、可选列，含文件名列）。
  Widget _desktopSongTable(CloudAccount account) {
    final all = _desktopSongs(account);
    final sort = _sort;
    final songs = sort == null ? all : [for (final i in desktopTrackOrder(all, sort)) all[i]];
    return LayoutBuilder(builder: (context, constraints) => DesktopTrackColumnsBuilder(builder: (context) {
      final columns = DesktopTrackColumns.of(constraints.maxWidth - desktopTableInset * 2, table: 'cloud');
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DesktopTrackHeader(columns: columns, sort: sort, onSort: (s) => setState(() => _sort = s)),
        for (final (i, m) in songs.indexed)
          DesktopTrackRow(
            key: ValueKey(m['id']),
            item: m,
            index: i,
            columns: columns,
            selectMode: false,
            isSelected: false,
            onActivate: () => _play(i, songs),
            onContextMenu: (anchor) => _desktopSongMenu(songs, i, anchor),
            onMore: (anchor) => _desktopSongMenu(songs, i, anchor),
            rows: songs,
            onSelectionContextMenu: _desktopSelectionMenu,
          ),
        const SizedBox(height: 28),
      ]);
    }));
  }

  Future<void> _desktopSongMenu(List<MusicInfo> songs, int index, Rect anchor) async {
    final r = await showIosPullDownMenu<int>(context: context, anchor: anchor, sections: [
      IosMenuSection([
        IosMenuItem(0, i18n.t('play'), icon: CupertinoIcons.play),
        IosMenuItem(1, i18n.t('cloud_download_song'), icon: CupertinoIcons.arrow_down_circle),
      ]),
    ]);
    if (r == 0) {
      // 菜单里的「播放」是单曲播放，只把这一首加进播放列表；激活行（onActivate）才是整列表播放。
      await playSingle(songs[index]);
    } else if (r == 1) {
      handleSongDownload(songs[index]);
    }
  }

  // 多选时的菜单：按显示顺序播放选中的歌曲（替换播放列表），或全部下载。
  Future<void> _desktopSelectionMenu(List<MusicInfo> selection, Rect anchor) async {
    if (selection.isEmpty) return;
    final r = await showIosPullDownMenu<int>(context: context, anchor: anchor, sections: [
      IosMenuSection([
        IosMenuItem(0, i18n.t('play'), icon: CupertinoIcons.play),
        IosMenuItem(1, i18n.t('cloud_download_song'), icon: CupertinoIcons.arrow_down_circle),
      ]),
    ]);
    if (r == 0) {
      await _play(0, selection);
    } else if (r == 1) {
      handleSongsDownload(selection);
    }
  }

  // 把当前文件夹导入为歌单；已导入过则同步增删。
  Future<void> _import() => _run(() async {
    final account = _account!;
    final name = _isRoot ? account.name : (widget.folderName ?? account.name);
    final r = await importCloudFolder(account, _folderId, name, _files ?? const []);
    toast(
      r.created
          ? i18n.t('cloud_import_created', {'name': name, 'count': r.total})
          : i18n.t('cloud_import_synced', {'added': r.added, 'removed': r.removed}),
      'long',
    );
    if (mounted) setState(() {});
  });

  Future<void> _songMenu(CloudFile file) async {
    final account = _account;
    if (account == null) return;
    final r = await showIosActionSheet(context: context, title: file.track?.title ?? file.name, actions: [
      IosAlertAction(i18n.t('play')),
      IosAlertAction(i18n.t('cloud_download_song')),
      IosAlertAction(i18n.t('cancel'), cancel: true),
    ]);
    final info = cloudFolderSongs(account, _files ?? const []).where((m) => cloudMetaOf(m)?['file'] == file.id).firstOrNull;
    if (info == null) return;
    if (r == 0) {
      await playSingle(info);
    } else if (r == 1) {
      handleSongDownload(info);
    }
  }

  Future<void> _backup() => _run(() async {
    final data = await buildListBackupData();
    await uploadCloudBackup(_account!, gzip.encode(utf8.encode(legacyJsonEncode(data))));
    toast(i18n.t('cloud_backup_done'));
  });

  Future<void> _restore() => _run(() async {
    final bytes = await readCloudBackup(_account!);
    if (bytes == null) {
      // 没有可恢复的备份是对用户操作的结果说明，用警告框而不是 toast（iOS 上没有 toast）。
      if (mounted) await showFailureAlert(i18n.t('cloud_backup_none'), context: context);
      return;
    }
    final data = legacyJsonDecode(utf8.decode(gzip.decode(bytes)));
    final skipTip = await importListBackupData(data);
    if (!skipTip) toast(i18n.t('setting_backup_part_import_list_tip_success'));
  });

  Future<void> _rename() async {
    final account = _account;
    if (account == null) return;
    final name = await showIosTextPrompt(context: context, title: i18n.t('cloud_rename'), initialText: account.name, maxLength: 40);
    if (name == null || name.trim().isEmpty) return;
    await renameCloudAccount(account.id, name.trim());
  }

  Future<void> _logout() async {
    final account = _account;
    if (account == null) return;
    final r = await showIosAlert(
      context: context,
      title: i18n.t('cloud_logout'),
      message: i18n.t('cloud_logout_confirm', {'name': account.name}),
      actions: [
        IosAlertAction(i18n.t('cancel'), cancel: true),
        IosAlertAction(i18n.t('cloud_logout'), destructive: true),
      ],
    );
    if (r != 1) return;
    await removeCloudAccount(account.id);
  }

  Future<void> _relogin() async {
    final account = _account;
    if (account == null) return;
    await navigations.pushCloudLoginScreen(widget.componentId, account.provider);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final account = _account;
    final provider = account == null ? null : cloudProviderById(account.provider);
    final files = _files;
    final folders = (files ?? const <CloudFile>[]).where((f) => f.isDir).toList();
    final songs = _songs;
    final imported = account != null && cloudFolderList(account, _folderId) != null;
    return CloudPage(
      componentId: widget.componentId,
      title: _title,
      busy: _busy,
      miniPlayer: true,
      children: [
        if (account != null && account.expired)
          IosSection(footer: i18n.t('cloud_login_expired_tip'), children: [
            IosRow(title: i18n.t('cloud_relogin'), tinted: true, centerTitle: true, onTap: _relogin),
          ]),
        if (_error.isNotEmpty) IosEmptyState.error(inline: true, message: _error, onRetry: _load),
        if (songs.isNotEmpty)
          IosSection(
            footer: i18n.t('cloud_import_tip'),
            children: [
              IosRowDivided(children: [
                IosRow(
                  title: i18n.t('cloud_play_all', {'count': songs.length}),
                  leading: const IosIconTile(CupertinoIcons.play_fill),
                  onTap: () => _play(0),
                ),
                IosRow(
                  title: imported ? i18n.t('cloud_import_sync') : i18n.t('cloud_import'),
                  leading: const IosIconTile(CupertinoIcons.music_note_list),
                  disabled: _busy,
                  onTap: _import,
                ),
              ]),
            ],
          ),
        if (files == null && _error.isEmpty)
          Padding(
            padding: EdgeInsets.only(top: scaleSizeH(40)),
            child: const IosLoadingView(),
          )
        else if (files != null && folders.isEmpty && songs.isEmpty)
          IosEmptyState(icon: CupertinoIcons.folder, title: i18n.t('cloud_folder_empty'), inline: true)
        else if (files != null)
          IosSection(
            header: i18n.t('cloud_files_count', {'folders': folders.length, 'songs': songs.length}),
            children: [
              if (!isDesktopPlatform || folders.isNotEmpty)
              IosRowDivided(children: [
                  for (final f in folders)
                    IosRow(
                      title: f.name,
                      leading: const IosIconTile(CupertinoIcons.folder_fill, muted: true),
                      chevron: true,
                      onTap: () => navigations.pushCloudBrowserScreen(widget.componentId, widget.accountId, folderId: f.id, folderName: f.name),
                    ),
                  if (!isDesktopPlatform)
                  for (final f in songs)
                    IosRow(
                      title: f.track?.title ?? f.name,
                      subtitle: _songSubtitle(f),
                      leading: const IosIconTile(CupertinoIcons.music_note, muted: true),
                      trailing: Semantics(
                        button: true,
                        label: i18n.t('list_more'),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _songMenu(f),
                          child: SizedBox.square(
                            dimension: IosMetrics.touchTarget,
                            child: Icon(CupertinoIcons.ellipsis_circle, size: scaleSizeW(20), color: IosColors.secondaryLabel(theme)),
                          ),
                        ),
                      ),
                      onTap: () => _playFile(f),
                    ),
                ]),
            ],
          ),
        if (isDesktopPlatform && account != null && songs.isNotEmpty) _desktopSongTable(account),
        if (_isRoot && account != null)
          IosSection(
            header: i18n.t('cloud_account'),
            footer: provider != null && !provider.supportsBackup ? i18n.t('cloud_backup_unsupported') : i18n.t('cloud_backup_tip'),
            children: [
              IosRowDivided(children: [
                if (provider != null && provider.supportsBackup) ...[
                  IosRow(title: i18n.t('cloud_backup'), leading: const IosIconTile(CupertinoIcons.cloud_upload), disabled: _busy || account.expired, onTap: _backup),
                  IosRow(title: i18n.t('cloud_restore'), leading: const IosIconTile(CupertinoIcons.cloud_download), disabled: _busy || account.expired, onTap: _restore),
                ],
                IosRow(title: i18n.t('cloud_relogin'), leading: const IosIconTile(CupertinoIcons.person_crop_circle), onTap: _relogin),
                IosRow(title: i18n.t('cloud_rename'), leading: const IosIconTile(CupertinoIcons.pencil), onTap: _rename),
              ]),
            ],
          ),
        // 退出登录单独成组放在最底部，避免和常用操作挨在一起被误点。
        if (_isRoot && account != null)
          IosSection(children: [
            IosRow(title: i18n.t('cloud_logout'), destructive: true, centerTitle: true, onTap: _logout),
          ]),
        if (_isRoot && account != null)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: scaleSizeW(20)),
            child: MuseloText(cloudProviderName(account.provider), size: IosType.ptFootnote, color: IosColors.tertiaryLabel(theme)),
          ),
      ],
    );
  }
}
