import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';

import '../../components/common/input.dart';
import '../../components/common/text.dart';
import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/page_content.dart';
import '../../core/cloud/accounts.dart' show cloudAccounts, initCloudAccounts;
import '../../core/cloud/downloads.dart';
import '../../core/cloud/library.dart';
import '../../core/cloud/models.dart';
import '../../core/cloud/providers.dart' show cloudProviderById;
import '../../core/share.dart' show localMusicFilePath;
import '../../lang/i18n.dart';
import '../../models/types.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/log.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import 'folder_picker.dart' show showCloudFolderPicker;
import '../home/components/bottom_chrome.dart' show FloatingMiniPlayerOverlay, floatingMiniPlayerInset;

String cloudProviderName(String providerId) => i18n.t('cloud_provider_$providerId');

/// 错误提示文字：登录失效时提示重新登录。
String cloudErrorText(Object error) {
  if (error is CloudAuthExpired) return i18n.t('cloud_login_expired');
  final s = error.toString();
  return s.startsWith('Exception: ') ? s.substring(11) : s;
}

/// 提示 / 警告框里给用户看的失败原因：登录失效、文件过大、网盘不支持、没有可上传的文件这几种有明确说明；
/// 其余（HTTP 状态码、服务器或系统的原始报错）用户看不懂，一律给通用说明，原文由调用方写进日志。
String cloudFailureReason(Object error) {
  if (error is CloudAuthExpired) return i18n.t('cloud_login_expired_tip');
  if (error is CloudUnsupported) return i18n.t('cloud_unsupported_tip');
  if (error is CloudUploadTooLarge) return i18n.t('cloud_upload_too_large', {'size': '${cloudUploadMaxBytes ~/ 1024 ~/ 1024} MB'});
  if (error is _NoUploadFile) return i18n.t('cloud_upload_no_file');
  return i18n.t('failure_check_network');
}

/// 歌曲在本机没有文件、也不能下载（批量上传时跳过并计入失败）。
class _NoUploadFile implements Exception {
  const _NoUploadFile();
}

/// 下载歌曲到本机（歌单、排行榜、网盘等歌曲菜单中的「下载音乐」）：加入下载列表，进度在收藏页右上角的下载列表里查看。
void handleSongDownload(MusicInfo musicInfo) {
  toast(i18n.t('cloud_download_start', {'name': musicInfo.name}));
  CloudDownloads.instance.add(musicInfo).then((path) {
    toast(i18n.t('cloud_download_done', {'name': musicInfo.name}), 'long');
  }).catchError((Object error) {
    if (error is CloudDownloadCanceled) return;
    // 下载在后台进行、完成时用户可能在做别的事：失败保留不打断的轻提示（原因用平实说明，原文写日志）
    log.warn('[下载] ${musicInfo.name} 下载失败：$error');
    toast(i18n.t('cloud_download_failed', {'message': cloudFailureReason(error)}), 'long');
  });
}

/// 批量下载（桌面多行选中时菜单里的「下载音乐」）：能下载的歌曲逐首加入下载列表，只提示一次；
/// 不能下载的（本地歌曲等）跳过。完成与失败在下载列表里查看，失败原文写日志。
void handleSongsDownload(List<MusicInfo> songs) {
  final list = [for (final s in songs) if (songDownloadKeyOf(s) != null) s];
  if (list.isEmpty) return;
  if (list.length == 1) return handleSongDownload(list.first);
  toast(i18n.t('cloud_download_batch_start', {'count': '${list.length}'}));
  for (final song in list) {
    CloudDownloads.instance.add(song).then<void>((_) {}, onError: (Object error) {
      if (error is CloudDownloadCanceled) return;
      log.warn('[下载] ${song.name} 下载失败：$error');
    });
  }
}

/// 网盘相关页面的通用外框：导航栏 + 可滚动内容。
class CloudPage extends StatelessWidget {
  final String componentId;
  final String title;
  final bool busy;
  final Widget? trailing;
  final List<Widget>? children;
  final Widget? body;

  /// 底部显示与首页相同的浮动迷你播放器（有歌曲时才出现）：浏览网盘、网络存储与媒体服务器时，
  /// 点歌播放后能直接看到正在播放的歌曲并进入播放详情。列表底部为它让出空间，可滚到胶囊下方。
  final bool miniPlayer;
  const CloudPage({
    super.key,
    required this.componentId,
    required this.title,
    this.busy = false,
    this.trailing,
    this.children,
    this.body,
    this.miniPlayer = false,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = miniPlayer ? floatingMiniPlayerInset(context) : 0.0;
    final column = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      IosNavBar(
        title: title,
        onBack: () => navigations.pop(componentId),
        busy: busy,
        trailing: trailing,
      ),
      Expanded(
        child: body ??
            ListView(
              padding: EdgeInsets.only(top: scaleSizeH(8), bottom: scaleSizeH(40) + bottomInset),
              children: children ?? const [],
            ),
      ),
    ]);
    if (!miniPlayer) return PageContent(child: column);
    return PageContent(bottomSafeArea: false, child: FloatingMiniPlayerOverlay(child: column));
  }
}

/// 已登录、支持上传的网盘与网络存储账号（登录失效的不列出）
List<CloudAccount> uploadableCloudAccounts() => [
  for (final a in cloudAccounts.value)
    if (!a.expired && (cloudProviderById(a.provider)?.supportsBackup ?? false)) a,
];

/// 选择上传到哪个网盘的哪个文件夹；没有可上传的网盘时提示并返回 null。
Future<({CloudAccount account, CloudUploadTarget target})?> _pickUploadTarget(BuildContext context, String message) async {
  await initCloudAccounts();
  if (!context.mounted) return null;
  final accounts = uploadableCloudAccounts();
  if (accounts.isEmpty) {
    await showIosAlert(context: context, title: i18n.t('cloud_upload_song'), message: i18n.t('cloud_upload_none'));
    return null;
  }
  final r = await showIosActionSheet(
    context: context,
    title: i18n.t('cloud_upload_song'),
    message: message,
    actions: [
      for (final a in accounts) IosAlertAction('${a.name} · ${cloudProviderName(a.provider)}'),
      IosAlertAction(i18n.t('cancel'), cancel: true),
    ],
  );
  if (r == null || r < 0 || r >= accounts.length) return null;
  final account = accounts[r];
  if (!context.mounted) return null;
  // 选择上传到网盘里的哪个文件夹（默认上次选的，首次为「Muselo/Music」）
  final target = await showCloudFolderPicker(context, account);
  if (target == null) return null;
  return (account: account, target: target);
}

/// 提示里的上传位置：「账号/文件夹」，根目录只显示账号。
String _driveLabel(CloudAccount account, CloudUploadTarget target) =>
    target.path.isEmpty ? account.name : '${account.name}/${target.display}';

/// 本地音乐「上传到网盘」：选择已登录的网盘后在后台上传，开始、完成与失败用轻提示告知。
Future<void> handleUploadLocalSong(BuildContext context, MusicInfo song) async {
  final path = song.meta['filePath']?.toString() ?? '';
  if (path.isEmpty) return;
  final picked = await _pickUploadTarget(context, i18n.t('cloud_upload_tip'));
  if (picked == null) return;
  final (:account, :target) = picked;
  toast(i18n.t('cloud_upload_start', {'name': song.name}));
  try {
    final result = await uploadLocalSong(account, path, folderId: target.folderId);
    toast(
      i18n.t(result == CloudUploadResult.exists ? 'cloud_upload_exists' : 'cloud_upload_done', {'name': song.name, 'drive': _driveLabel(account, target)}),
      'long',
    );
  } catch (error) {
    // 上传在后台进行：失败保留不打断的轻提示（原因用平实说明，原文写日志）
    log.warn('[网盘] 上传 ${song.name} 失败：$error');
    toast(i18n.t('cloud_upload_failed', {'message': cloudFailureReason(error)}), 'long');
  }
}

/// 歌曲在本机的文件：本地音乐与已下载的歌曲直接用；在线、网盘歌曲还没下载时先下载到本机。
/// 不能下载的歌曲返回 null。
Future<String?> _songFileForUpload(MusicInfo song) async {
  final path = await localMusicFilePath(song);
  if (path != null) return path;
  if (song.source == 'local' || songDownloadKeyOf(song) == null) return null;
  return CloudDownloads.instance.add(song);
}

/// 多选歌曲「上传到网盘」：选一次网盘与文件夹，逐首上传（还没下载的在线歌曲先下载），最后汇总提示。
Future<void> handleUploadSongs(BuildContext context, List<MusicInfo> songs) async {
  if (songs.isEmpty) return;
  if (songs.length == 1 && songs.first.source == 'local') return handleUploadLocalSong(context, songs.first);
  final picked = await _pickUploadTarget(context, i18n.t('cloud_upload_batch_tip', {'count': '${songs.length}'}));
  if (picked == null) return;
  final (:account, :target) = picked;
  final drive = _driveLabel(account, target);
  toast(i18n.t('cloud_upload_batch_start', {'count': '${songs.length}', 'drive': drive}));
  var uploaded = 0;
  var exists = 0;
  final failed = <String>[];
  Object? lastError;
  for (final song in songs) {
    try {
      final path = await _songFileForUpload(song);
      if (path == null) throw const _NoUploadFile();
      final result = await uploadLocalSong(account, path, folderId: target.folderId);
      if (result == CloudUploadResult.exists) {
        exists++;
      } else {
        uploaded++;
      }
    } catch (error) {
      log.warn('[网盘] 上传 ${song.name} 失败：$error');
      failed.add(song.name);
      lastError = error;
    }
  }
  final summary = i18n.t('cloud_upload_batch_done', {
    'drive': drive,
    'uploaded': '$uploaded',
    'exists': '$exists',
    'failed': '${failed.length}',
  });
  toast(lastError == null ? summary : '$summary\n${cloudFailureReason(lastError)}', 'long');
}

/// 设置项样式的输入框：输入即回调，不依赖失去焦点。
class CloudField extends StatelessWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? placeholder;
  final bool secure;
  final TextInputType? keyboardType;
  final bool autofocus;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  const CloudField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.placeholder,
    this.secure = false,
    this.keyboardType,
    this.autofocus = false,
    this.autofillHints,
    this.textInputAction,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return IosRowShell(
      padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.rowInset, scaleSizeH(11), IosMetrics.rowInset, scaleSizeH(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        MuseloText(label, size: IosType.ptBody, color: IosColors.label(theme)),
        SizedBox(height: scaleSizeH(8)),
        MuseloInput(
          value: value,
          onChangeText: onChanged,
          backgroundColor: theme.tokens.searchField,
          borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(10))),
          height: scaleSizeH(38),
          size: IosType.ptSubhead,
          placeholder: placeholder,
          placeholderColor: IosColors.tertiaryLabel(theme),
          secureTextEntry: secure,
          clearBtn: !secure,
          keyboardType: keyboardType,
          autoFocus: autofocus,
          autofillHints: autofillHints,
          returnKeyType: textInputAction,
          onSubmitEditing: onSubmitted,
        ),
      ]),
    );
  }
}
