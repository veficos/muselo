import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../../components/ios/ios_list.dart';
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
import '../player/max_cache.dart';
import '_rows.dart';

class ResourceCache extends StatefulWidget {
  const ResourceCache({super.key});
  @override
  State<ResourceCache> createState() => _ResourceCacheState();
}

class _ResourceCacheState extends State<ResourceCache> {
  bool _cleaning = false;
  String? _cacheSize;

  void _handleGetAppCacheSize() {
    Future.wait<num>([getAppCacheSize(), getCacheSize()]).then((sizes) {
      if (!mounted) return;
      final count = sizes[0] + sizes[1];
      setState(() => _cacheSize = sizeFormate(count));
    });
  }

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

  /// 选新的缓存位置：搬移已缓存的歌曲后写入设置；无法写入时给出警告框，位置不变。
  Future<void> _changeCacheDir() async {
    final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: i18n.t('setting_storage_cache_dir_change'));
    if (dir == null || dir.isEmpty || !mounted) return;
    await _applyCacheDir(dir);
  }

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
      final name = current.split(RegExp(r'[\\/]')).lastWhere((p) => p.isNotEmpty, orElse: () => current);
      // iOS 只能用应用沙盒里的目录：只显示位置，不能更改。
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
            IosRow(
              title: name,
              subtitle: current,
              value: custom.isEmpty ? context.t('setting_storage_cache_dir_default') : null,
              leading: const IosIconTile(CupertinoIcons.folder_fill, muted: true),
            ),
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
