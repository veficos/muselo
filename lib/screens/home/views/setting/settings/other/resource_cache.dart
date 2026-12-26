import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../../components/common/text.dart';
import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../core/common.dart' show updateSetting;
import '../../../../../../desktop/path_row.dart';
import '../../../../../../plugins/player/track_player.dart' show trackPlayer;
import '../../../../../../store/setting/hook.dart' show SettingValueBuilder;
import '../../../../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../../../../lang/i18n.dart';
import '../../../../../../plugins/player/utils.dart'
    show getCacheSize, clearCache;
import '../../../../../../utils/common.dart' show sizeFormate;
import '../../../../../../utils/data.dart' show clearMusicUrl;
import '../../../../../../utils/native_modules/cache.dart';
import '../../../../../../utils/tools.dart';
import '../../components/button.dart' as setting;
import '../../components/setting_switch.dart';
import '../player/max_cache.dart';
import '_rows.dart';

/// 「歌曲与图片缓存」分组（大小、上限、清理）与「缓存位置」分组（显示 / 更改 / 打开 / 恢复默认）。
class ResourceCache extends StatefulWidget {
  const ResourceCache({super.key});
  @override
  State<ResourceCache> createState() => _ResourceCacheState();
}

class _ResourceCacheState extends State<ResourceCache> {
  bool _cleaning = false;
  String? _cacheSize;

  // 缓存大小 = 应用缓存 + 播放器缓存。
  void _handleGetAppCacheSize() {
    Future.wait<num>([getAppCacheSize(), getCacheSize()]).then((sizes) {
      if (!mounted) return;
      final count = sizes[0] + sizes[1];
      setState(() => _cacheSize = sizeFormate(count));
    });
  }

  // 清理全部缓存：应用缓存、播放缓存、播放地址缓存，并重置通知权限与电池优化的检查标记。
  void _handleCleanCache() {
    if (_cacheSize == null) return;
    confirmDialog(
      title: i18n.t('setting_other_cache_clear_btn'),
      message: i18n.t('confirm_tip'),
      confirmButtonText: i18n.t('setting_other_cache_clear_btn'),
      destructive: true,
    ).then((confirm) {
      if (!confirm || !mounted) return;
      setState(() => _cleaning = true);
      Future.wait<void>([
            clearAppCache(),
            clearCache(),
            clearMusicUrl(),
            resetNotificationPermissionCheck(),
            resetIgnoringBatteryOptimizationCheck(),
          ])
          .then((_) {
            toast(i18n.t('setting_other_cache_clear_success_tip'));
          })
          .whenComplete(() {
            if (!mounted) return;
            _handleGetAppCacheSize();
            setState(() => _cleaning = false);
          });
    });
  }

  @override
  void initState() {
    super.initState();
    _handleGetAppCacheSize();
  }

  bool _moving = false;

  /// 选新的缓存位置：搬移已缓存的歌曲后写入设置；无法写入时弹警告框，位置保持不变。
  Future<void> _changeCacheDir() async {
    final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: i18n.t('setting_storage_cache_dir_change'));
    if (dir == null || dir.isEmpty || !mounted) return;
    await _applyCacheDir(dir);
  }

  // 切换缓存根目录（空串为恢复默认）：搬移成功后才写入设置。
  Future<void> _applyCacheDir(String dir) async {
    setState(() => _moving = true);
    try {
      await trackPlayer.changeCacheRoot(dir);
      updateSetting({'player.cacheDir': dir});
    } on FileSystemException {
      if (mounted) {
        await showFailureAlert(i18n.t('setting_storage_cache_dir_failed'), message: i18n.t('setting_storage_cache_dir_failed_tip'), context: context);
      }
    } finally {
      if (mounted) {
        setState(() => _moving = false);
        _handleGetAppCacheSize();
      }
    }
  }

  // 打开前先确保目录存在（创建失败也照常尝试打开）。
  Future<void> _openCacheDir() async {
    final dir = Directory(trackPlayer.cacheDir);
    await dir.create(recursive: true).catchError((_) => dir);
    await launchUrl(Uri.file(dir.path));
  }

  Widget _location(BuildContext context) => SettingValueBuilder<dynamic>(
    settingKey: 'player.cacheDir',
    builder: (context, value) {
      final custom = value?.toString().trim() ?? '';
      final current = trackPlayer.cacheDirFor(custom);
      // iOS 只能用应用沙盒里的目录：只显示位置，不能更改
      final changeable = !Platform.isIOS;
      return IosSection(
        header: context.t('setting_storage_cache_dir'),
        footer: changeable ? context.t('setting_storage_cache_dir_tip') : null,
        children: [
          if (isDesktopPlatform)
            DesktopPathRow(
              path: current,
              badge: custom.isEmpty ? context.t('setting_storage_cache_dir_default') : null,
              leading: const IosIconTile(CupertinoIcons.folder_fill, muted: true),
              onOpen: _openCacheDir,
            )
          else
            _MobileCacheDirRow(path: current, custom: custom),
          if (changeable)
            IosRow(title: context.t('setting_storage_cache_dir_change'), tinted: true, disabled: _moving, onTap: _moving ? null : _changeCacheDir),
          if (isDesktopPlatform) IosRow(title: context.t('setting_storage_cache_dir_open'), tinted: true, onTap: _openCacheDir),
          if (changeable && custom.isNotEmpty)
            IosRow(title: context.t('setting_storage_cache_dir_reset'), tinted: true, disabled: _moving, onTap: _moving ? null : () => _applyCacheDir('')),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [_section(context), _location(context)]);
  }

  Widget _section(BuildContext context) {
    return IosSection(
      header: context.t('setting_storage_cache'),
      footer: context.t('setting_storage_cache_tip'),
      children: [
        SettingInfoRow(
          title: context.t('setting_other_cache_size'),
          value:
              _cacheSize ??
              settingLabel(context.t('setting_other_cache_getting')),
        ),
        const MaxCache(),
        const SettingSwitch('player.preBuffer', 'setting_play_prebuffer'),
        setting.Button(
          context.t('setting_other_cache_clear_btn'),
          destructive: true,
          disabled: _cleaning || _cacheSize == null,
          onPress: _handleCleanCache,
        ),
      ],
    );
  }
}


/// 手机的缓存位置行：第一行是看得懂的位置名（默认位置显示「应用内部存储」并带「默认」标记，自选时为所选文件夹名），
/// 第二行把路径换成「内部存储 › Music › MuseloCache」这样的层级，而不是把 /data/user/0/… 整串路径按斜杠折成好几行。
/// 轻点或长按弹出菜单复制完整路径。
class _MobileCacheDirRow extends StatelessWidget {
  final String path;

  /// 设置中的自选文件夹（空为默认位置）。
  final String custom;
  const _MobileCacheDirRow({required this.path, required this.custom});

  Future<void> _menu(BuildContext context) async {
    final id = await showIosPullDownMenu<String>(
      context: context,
      anchor: iosMenuAnchorOf(context),
      sections: [
        IosMenuSection([IosMenuItem('copy', i18n.t('path_copy'), icon: CupertinoIcons.doc_on_doc)]),
      ],
    );
    if (id != 'copy') return;
    clipboardWriteText(path);
    toast(i18n.t('plugin_folder_copied'));
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDefault = custom.isEmpty;
    final title = isDefault ? context.t('setting_storage_cache_dir_app') : storagePathLeaf(custom);
    final crumbs = storagePathCrumbs(context, path);
    final secondary = IosColors.secondaryLabel(theme);
    return Builder(builder: (context) => GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () => _menu(context),
      child: IosRow(
        title: title,
        leading: IosIconTile(isDefault ? CupertinoIcons.device_phone_portrait : CupertinoIcons.folder_fill, muted: true),
        onTap: () => _menu(context),
        content: Semantics(
          label: '$title, $path',
          excludeSemantics: true,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: MuseloText(title, size: IosType.ptBody, color: IosColors.label(theme), numberOfLines: 1)),
              if (isDefault) ...[
                SizedBox(width: scaleSizeW(6)),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: scaleSizeW(6), vertical: scaleSizeH(1)),
                  decoration: BoxDecoration(
                    color: theme.tokens.fill,
                    borderRadius: BorderRadius.circular(scaleSizeW(4)),
                  ),
                  child: MuseloText(context.t('setting_storage_cache_dir_default'), size: IosType.ptCaption2, color: secondary, numberOfLines: 1),
                ),
              ],
            ]),
            SizedBox(height: scaleSizeH(3)),
            MuseloText(crumbs.join(' › '), size: IosType.ptFootnote, color: secondary, numberOfLines: 2),
          ]),
        ),
      ),
    ));
  }
}

/// 路径最后一级的名字（空路径原样返回）。
String storagePathLeaf(String path) {
  final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
  return parts.isEmpty ? path : parts.last;
}

/// 把手机上的绝对路径换成给人看的层级：共享存储根换成「内部存储」，应用沙盒换成「应用数据」；
/// 其他路径按分隔符拆开。
List<String> storagePathCrumbs(BuildContext context, String path) {
  final rules = <(RegExp, String)>[
    // Android 共享存储（/storage/emulated/0、/sdcard）
    (RegExp(r'^(/storage/emulated/\d+|/sdcard|/mnt/sdcard)(?=/|$)'), context.t('storage_internal')),
    // Android 应用私有目录（/data/user/0/<包名>、/data/data/<包名>）
    (RegExp(r'^/data/(user/\d+|data)/[^/]+(?=/|$)'), context.t('storage_app_data')),
    // iOS 应用沙盒
    (RegExp(r'^(/private)?/var/mobile/Containers/Data/Application/[^/]+(?=/|$)'), context.t('storage_app_data')),
  ];
  for (final (re, label) in rules) {
    final m = re.firstMatch(path);
    if (m == null) continue;
    final rest = path.substring(m.end).split('/').where((p) => p.isNotEmpty);
    return [label, ...rest];
  }
  // SD 卡等其他存储（/storage/XXXX-XXXX）：保留卷名作第一级
  final sd = RegExp(r'^/storage/([^/]+)(?=/|$)').firstMatch(path);
  if (sd != null) {
    return [sd.group(1)!, ...path.substring(sd.end).split('/').where((p) => p.isNotEmpty)];
  }
  return path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty).toList();
}
