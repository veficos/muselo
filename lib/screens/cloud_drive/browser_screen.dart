import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/text.dart';
import '../../components/song_file_actions.dart' show handleSongFileAction;
import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_pull_down_menu.dart';
import '../../components/ios/ios_states.dart';
import '../../components/ios/ios_text_prompt.dart';
import '../../components/ios/ios_theme.dart';
import '../../core/cloud/accounts.dart';
import '../../core/cloud/drive.dart';
import '../../core/cloud/library.dart';
import '../../core/cloud/models.dart';
import '../../core/cloud/providers.dart';
import '../../core/song_file_ops.dart' show normalizeSongFileBase;
import '../../core/player/play_queue.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../theme/theme.dart';
import '../../utils/legacy_json.dart';
import '../../utils/common.dart' show formatPlayTime2;
import '../../utils/log.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import '../../models/types.dart';
import '../home/views/setting/settings/backup/actions.dart' show buildListBackupData, importListBackupData;
import 'actions.dart';
import 'folder_picker.dart' show showCloudFolderPicker;

/// 网盘文件夹浏览页：列出全部文件，进入子文件夹、播放或下载歌曲、把文件夹导入为歌单；
/// 网盘支持时可新建文件夹，并对文件和文件夹重命名、移动、删除。
///
/// [folderId] 为空时是账号根目录页，额外提供账号操作：歌单备份与恢复、重新登录、重命名和退出登录。
/// 账号被移除时自动返回；登录失效恢复后自动重新加载。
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
  if (bytes < 1024) return '$bytes B';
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

  // ---------------------------------------------------------------- 文件菜单

  // 文件 id → 歌曲信息（只含音频文件），菜单里的播放、下载和歌曲文件操作用它。
  MusicInfo? _songOf(CloudFile file) {
    final account = _account;
    if (account == null) return null;
    return cloudFolderSongs(account, _files ?? const []).where((m) => cloudMetaOf(m)?['file'] == file.id).firstOrNull;
  }

  static Rect _rectOf(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return Rect.zero;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  // 文件或文件夹的菜单：打开/播放/下载，以及网盘支持的重命名、移动、删除。
  Future<void> _entryMenu(CloudFile f, Rect anchor) async {
    final drive = _drive;
    final account = _account;
    if (drive == null || account == null) return;
    final song = f.isDir ? null : _songOf(f);
    final manage = !account.expired;
    final canRename = manage && (f.isDir ? drive.canRenameFolder : drive.canRename);
    final canMove = manage && (f.isDir ? drive.canMoveFolder : drive.canMove);
    final canDelete = manage && (f.isDir ? drive.canDeleteFolder : drive.canDelete);
    final r = await showIosPullDownMenu<String>(context: context, anchor: anchor, sections: [
      if (f.isDir)
        IosMenuSection([IosMenuItem('open', i18n.t('cloud_file_open'), icon: CupertinoIcons.folder)])
      else if (song != null)
        IosMenuSection([
          IosMenuItem('play', i18n.t('play'), icon: CupertinoIcons.play),
          IosMenuItem('download', i18n.t('cloud_download_song'), icon: CupertinoIcons.arrow_down_circle),
        ]),
      if (canRename || canMove)
        IosMenuSection([
          if (canRename) IosMenuItem('rename', i18n.t(f.isDir ? 'cloud_folder_rename' : 'cloud_file_rename'), icon: CupertinoIcons.pencil),
          if (canMove) IosMenuItem('move', i18n.t('cloud_file_move'), icon: CupertinoIcons.folder_badge_minus),
        ]),
      if (canDelete) IosMenuSection([IosMenuItem('delete', i18n.t('cloud_file_delete'), icon: CupertinoIcons.trash, destructive: true)]),
    ]);
    if (r == null || !mounted) return;
    switch (r) {
      case 'open':
        _open(f);
      case 'play':
        await playSingle(song!);
      case 'download':
        handleSongDownload(song!);
      case 'rename' || 'move' || 'delete' when song != null:
        // 音频文件走歌曲的文件操作：同名歌词一起处理，并同步所有列表与下载记录。
        await handleSongFileAction(context, switch (r) { 'rename' => 'cloudRename', 'move' => 'cloudMove', _ => 'cloudDelete' }, song);
        await _load();
      case 'rename':
        await _renameEntry(f);
      case 'move':
        await _moveEntry(f);
      case 'delete':
        await _deleteEntry(f);
    }
  }

  void _open(CloudFile f) {
    if (f.isDir) {
      navigations.pushCloudBrowserScreen(widget.componentId, widget.accountId, folderId: f.id, folderName: f.name);
    } else if (isCloudAudioFile(f)) {
      unawaited(_playFile(f));
    }
  }

  // 执行文件管理操作：成功提示 [okKey]，失败提示原因；结束后重新读取文件夹。
  Future<void> _fileOp(String okKey, Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      toast(i18n.t(okKey));
    } catch (error) {
      log.warn('[网盘] 文件操作失败：$error');
      toast(i18n.t('song_file_failed', {'reason': cloudErrorText(error)}), 'long');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) await _load();
  }

  // 名称是否与当前文件夹里的其他项重名（[self] 为正在改名的项）。
  bool _nameTaken(String name, [CloudFile? self]) =>
      (_files ?? const <CloudFile>[]).any((o) => o.id != self?.id && o.name.toLowerCase() == name.toLowerCase());

  // 检查输入的名称：不合法或重名时提示并返回 null。
  String? _checkName(String input, [CloudFile? self]) {
    final name = normalizeSongFileBase(input);
    if (name == null) {
      toast(i18n.t('song_file_name_invalid'), 'long');
      return null;
    }
    // 只改大小写时允许（部分网盘不区分大小写，但改名本身是合理的）。
    if (_nameTaken(name, self) && !(self != null && self.name.toLowerCase() == name.toLowerCase())) {
      toast(i18n.t('cloud_folder_exists'), 'long');
      return null;
    }
    return name;
  }

  Future<void> _newFolder() async {
    final drive = _drive;
    if (drive == null) return;
    final input = await showIosTextPrompt(
      context: context,
      title: i18n.t('cloud_upload_new_folder'),
      placeholder: i18n.t('cloud_upload_new_folder_name'),
    );
    if (input == null) return;
    final name = _checkName(input);
    if (name == null) return;
    await _fileOp('cloud_folder_created', () => drive.createFolder(_folderId, name));
  }

  Future<void> _renameEntry(CloudFile f) async {
    final drive = _drive;
    if (drive == null) return;
    final input = await showIosTextPrompt(
      context: context,
      title: i18n.t(f.isDir ? 'cloud_folder_rename' : 'cloud_file_rename'),
      message: f.isDir ? '' : i18n.t('cloud_file_rename_tip'),
      initialText: f.name,
      confirmLabel: i18n.t('list_rename_button'),
    );
    if (input == null || input.trim() == f.name) return;
    final name = _checkName(input, f);
    if (name == null) return;
    await _fileOp('song_rename_done', () => f.isDir ? drive.renameFolder(f.id, name) : drive.rename(f.id, name));
  }

  Future<void> _moveEntry(CloudFile f) async {
    final drive = _drive;
    final account = _account;
    if (drive == null || account == null) return;
    final target = await showCloudFolderPicker(
      context,
      account,
      title: i18n.t('song_cloud_move_pick'),
      confirmLabel: i18n.t('song_cloud_move_here'),
      remember: false,
      excludeId: f.isDir ? f.id : null,
    );
    if (target == null || target.folderId == _folderId) return;
    await _fileOp('song_cloud_move_done', () => f.isDir ? drive.moveFolder(f.id, target.folderId) : drive.move(f.id, target.folderId));
  }

  Future<void> _deleteEntry(CloudFile f) async {
    final drive = _drive;
    if (drive == null) return;
    final ok = await confirmDialog(
      title: i18n.t(f.isDir ? 'cloud_folder_delete_title' : 'cloud_file_delete_title'),
      message: i18n.t(f.isDir ? 'cloud_folder_delete_tip' : 'cloud_file_delete_tip', {'name': f.name}),
      confirmButtonText: i18n.t('cloud_file_delete'),
      destructive: true,
    );
    if (!ok) return;
    await _fileOp('song_cloud_delete_done', () => f.isDir ? drive.deleteFolder(f.id) : drive.delete(f.id));
  }

  // 文件行：文件夹进入，音频播放，其他文件弹出菜单；右键（桌面）或长按（手机）也弹出菜单。
  Widget _entryRow(CloudFile f) {
    final theme = context.theme;
    final audio = isCloudAudioFile(f);
    final icon = f.isDir
        ? CupertinoIcons.folder_fill
        : audio
            ? CupertinoIcons.music_note
            : _fileIcon(f.ext);
    return Builder(builder: (rowContext) {
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapUp: (d) => _entryMenu(f, Rect.fromLTWH(d.globalPosition.dx, d.globalPosition.dy, 0, 0)),
        onLongPress: () => _entryMenu(f, _rectOf(rowContext)),
        child: IosRow(
          title: audio ? (f.track?.title ?? f.name) : f.name,
          subtitle: f.isDir ? null : (audio ? _songSubtitle(f) : _formatSize(f.size)),
          leading: IosIconTile(icon, muted: true),
          trailing: Builder(
            builder: (btnContext) => Semantics(
              button: true,
              label: i18n.t('list_more'),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _entryMenu(f, _rectOf(btnContext)),
                child: SizedBox.square(
                  dimension: IosMetrics.touchTarget,
                  child: Icon(CupertinoIcons.ellipsis_circle, size: scaleSizeW(20), color: IosColors.secondaryLabel(theme)),
                ),
              ),
            ),
          ),
          onTap: f.isDir || audio ? () => _open(f) : () => _entryMenu(f, _rectOf(rowContext)),
        ),
      );
    });
  }

  static IconData _fileIcon(String ext) => switch (ext) {
        'jpg' || 'jpeg' || 'png' || 'gif' || 'webp' || 'bmp' || 'heic' => CupertinoIcons.photo,
        'mp4' || 'mkv' || 'avi' || 'mov' || 'wmv' || 'flv' || 'webm' => CupertinoIcons.film,
        'lrc' || 'txt' || 'md' || 'json' || 'xml' || 'nfo' || 'cue' => CupertinoIcons.doc_text,
        'zip' || 'rar' || '7z' || 'tar' || 'gz' => CupertinoIcons.archivebox,
        _ => CupertinoIcons.doc,
      };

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
    final drive = _drive;
    final files = _files;
    final folders = (files ?? const <CloudFile>[]).where((f) => f.isDir).toList();
    final songs = _songs;
    final imported = account != null && cloudFolderList(account, _folderId) != null;
    return CloudPage(
      componentId: widget.componentId,
      title: _title,
      busy: _busy,
      miniPlayer: true,
      trailing: drive != null && drive.canCreateFolder && !(account?.expired ?? true)
          ? IosBarIconButton(icon: CupertinoIcons.folder_badge_plus, semanticLabel: i18n.t('cloud_upload_new_folder'), onPress: _newFolder)
          : null,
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
        else if (files != null && files.isEmpty)
          IosEmptyState(icon: CupertinoIcons.folder, title: i18n.t('cloud_folder_empty'), inline: true)
        else if (files != null)
          IosSection(
            header: i18n.t('cloud_files_count', {'folders': folders.length, 'files': files.length - folders.length}),
            children: [
              IosRowDivided(children: [for (final f in files) _entryRow(f)]),
            ],
          ),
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
