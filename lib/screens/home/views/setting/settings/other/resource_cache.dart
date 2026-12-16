import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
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

  @override
  Widget build(BuildContext context) {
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
