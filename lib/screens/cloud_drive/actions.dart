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
import '../../core/cloud/uploads.dart';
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

// 网盘页面共用的组件与操作：错误文案、歌曲下载/上传入口、页面外框和输入框。

/// 网盘类型的本地化名称。
String cloudProviderName(String providerId) => i18n.t('cloud_provider_$providerId');

/// 错误的显示文字：登录失效时给出重新登录提示，其他错误去掉 `Exception: ` 前缀后原样显示。
String cloudErrorText(Object error) {
  if (error is CloudAuthExpired) return i18n.t('cloud_login_expired');
  final s = error.toString();
  return s.startsWith('Exception: ') ? s.substring(11) : s;
}

/// 提示或警告框中给用户看的失败原因。
///
/// 登录失效、网盘不支持、文件过大、没有可上传的文件有专门说明；其余（HTTP 状态码、服务器或系统的原始报错）
/// 用户看不懂，统一显示通用说明，原文由调用方写进日志。
String cloudFailureReason(Object error) {
  if (error is CloudAuthExpired) return i18n.t('cloud_login_expired_tip');
  if (error is CloudUnsupported) return i18n.t('cloud_unsupported_tip');
  if (error is CloudUploadTooLarge) return i18n.t('cloud_upload_too_large', {'size': '${cloudUploadMaxBytes ~/ 1024 ~/ 1024} MB'});
  if (error is CloudNoUploadFile) return i18n.t('cloud_upload_no_file');
  return i18n.t('failure_check_network');
}

/// 歌曲菜单（歌单、排行榜、网盘等）中的「下载音乐」：加入下载列表，进度在收藏页右上角的下载列表里查看。
/// 开始和完成都有轻提示；用户取消不提示。
void handleSongDownload(MusicInfo musicInfo) {
  toast(i18n.t('cloud_download_start', {'name': musicInfo.name}));
  CloudDownloads.instance.add(musicInfo).then((path) {
    toast(i18n.t('cloud_download_done', {'name': musicInfo.name}), 'long');
  }).catchError((Object error) {
    if (error is CloudDownloadCanceled) return;
    // 下载在后台进行，失败时用户可能正在做别的事，所以只用不打断的轻提示；原因用平实说明，原文写日志。
    log.warn('[下载] ${musicInfo.name} 下载失败：$error');
    toast(i18n.t('cloud_download_failed', {'message': cloudFailureReason(error)}), 'long');
  });
}

/// 批量「下载音乐」（桌面端多选时的菜单项）：可下载的歌曲逐首加入下载列表，只提示一次；
/// 不能下载的（如本地歌曲）跳过。结果在下载列表里查看，失败原文写日志。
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

/// 网盘相关页面的通用外框：导航栏加可滚动内容。传入 [body] 时替代默认的 [children] 列表。
class CloudPage extends StatelessWidget {
  final String componentId;
  final String title;
  final bool busy;
  final Widget? trailing;
  final List<Widget>? children;
  final Widget? body;

  /// 是否在底部显示与首页相同的浮动迷你播放器（有歌曲时才出现）。
  ///
  /// 浏览网盘、网络存储和媒体服务器时点歌播放，可以直接看到正在播放的歌曲并进入播放详情。
  /// 列表底部会为它留出空间，内容能滚到胶囊下方。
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

/// 已登录且支持上传的网盘与网络存储账号；登录失效的不列出。
List<CloudAccount> uploadableCloudAccounts() => [
  for (final a in cloudAccounts.value)
    if (!a.expired && (cloudProviderById(a.provider)?.supportsBackup ?? false)) a,
];

// 先选目标网盘账号，再选其中的文件夹；没有可上传的网盘时弹框提示并返回 null，任一步取消也返回 null。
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
  // 再选网盘中的目标文件夹，默认上次选的，首次为「Muselo/Music」。
  final target = await showCloudFolderPicker(context, account);
  if (target == null) return null;
  return (account: account, target: target);
}

/// 提示中的上传位置「账号/文件夹」；根目录只显示账号。
String _driveLabel(CloudAccount account, CloudUploadTarget target) =>
    target.path.isEmpty ? account.name : '${account.name}/${target.display}';

/// 单首歌曲的「上传到网盘」（本地音乐、歌单歌曲菜单），等同于只传一首的 [handleUploadSongs]。
Future<void> handleUploadLocalSong(BuildContext context, MusicInfo song) => handleUploadSongs(context, [song]);

/// 「上传到网盘」：选一次网盘和文件夹，把歌曲逐首加入上传列表，进度在「下载与上传」列表查看。
///
/// 还没下载到本机的在线或网盘歌曲由上传队列先下载再上传。单首时提示开始和结果；多首时提示开始，
/// 全部结束后汇总上传、已存在、失败的数量。
Future<void> handleUploadSongs(BuildContext context, List<MusicInfo> songs) async {
  if (songs.isEmpty) return;
  final single = songs.length == 1;
  final picked = await _pickUploadTarget(
    context,
    single ? i18n.t('cloud_upload_tip') : i18n.t('cloud_upload_batch_tip', {'count': '${songs.length}'}),
  );
  if (picked == null) return;
  final (:account, :target) = picked;
  final drive = _driveLabel(account, target);
  final uploads = CloudUploads.instance;
  if (single) {
    final song = songs.first;
    toast(i18n.t('cloud_upload_start', {'name': song.name}));
    try {
      final result = await uploads.add(song, account, target, drive);
      toast(i18n.t(result == CloudUploadResult.exists ? 'cloud_upload_exists' : 'cloud_upload_done', {'name': song.name, 'drive': drive}), 'long');
    } catch (error) {
      // 上传在后台进行，失败只用不打断的轻提示；原因用平实说明，原文已由上传队列写日志。
      toast(i18n.t('cloud_upload_failed', {'message': cloudFailureReason(error)}), 'long');
    }
    return;
  }
  toast(i18n.t('cloud_upload_batch_start', {'count': '${songs.length}', 'drive': drive}));
  var uploaded = 0;
  var exists = 0;
  var failed = 0;
  Object? lastError;
  await Future.wait([
    for (final song in songs)
      uploads.add(song, account, target, drive).then((result) {
        if (result == CloudUploadResult.exists) {
          exists++;
        } else {
          uploaded++;
        }
      }, onError: (Object error) {
        failed++;
        lastError = error;
      }),
  ]);
  final summary = i18n.t('cloud_upload_batch_done', {
    'drive': drive,
    'uploaded': '$uploaded',
    'exists': '$exists',
    'failed': '$failed',
  });
  toast(lastError == null ? summary : '$summary\n${cloudFailureReason(lastError!)}', 'long');
}

/// 设置项样式的带标题输入框；每次输入都回调 [onChanged]，不等失去焦点。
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
