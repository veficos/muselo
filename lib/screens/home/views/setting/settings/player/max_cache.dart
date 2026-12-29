import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../../core/common.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../utils/tools.dart';

/// 缓存上限的预设（MiB）；'' 为不缓存，[unlimitedCacheSize] 为不限制。
const _presets = ['', '512', '1024', '2048', '4096', '8192', unlimitedCacheSize];

/// player.cacheSize 的「不限制」取值：缓存只增不删，直到手动清理。
const unlimitedCacheSize = 'unlimited';

/// 把配置中的 MiB 数规范为十进制字符串；0、空或无法解析都视为不缓存（''），「不限制」原样保留。
String normalizeCacheSize(dynamic raw) {
  final text = raw?.toString().trim() ?? '';
  if (text == unlimitedCacheSize) return unlimitedCacheSize;
  final n = int.tryParse(text);
  return n == null || n <= 0 ? '' : '$n';
}

/// 缓存上限的显示文字：不缓存 / 不限制 / 整 GiB 显示为 GiB，其余为 MiB。[size] 须已经过 [normalizeCacheSize]。
String cacheSizeLabel(BuildContext context, String size) {
  if (size.isEmpty) return context.t('setting_play_cache_size_no_cache');
  if (size == unlimitedCacheSize) return context.t('setting_play_cache_size_unlimited');
  final mib = int.parse(size);
  if (mib >= 1024 && mib % 1024 == 0) return '${mib ~/ 1024} GiB';
  return '$mib MiB';
}

/// 「缓存上限」行：值显示在行尾，点按弹出下拉菜单选择（不缓存 / 512 MiB / 1、2、4、8 GiB / 不限制；与「已用」同为二进制单位）。
/// 以前保存过的非预设值作为额外的勾选项保留，不会被改掉。
class MaxCache extends StatelessWidget {
  const MaxCache({super.key});

  Future<void> _pick(BuildContext context, String current) async {
    final options = [..._presets, if (!_presets.contains(current)) current];
    final picked = await showIosPullDownMenu<String>(
      context: context,
      anchor: iosMenuAnchorOf(context),
      sections: [
        IosMenuSection([
          for (final o in options) IosMenuItem(o, cacheSizeLabel(context, o), checked: o == current),
        ]),
      ],
    );
    if (picked == null || picked == current) return;
    updateSetting({'player.cacheSize': picked});
    toast(i18n.t('setting_play_cache_size_save_tip'));
  }

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<dynamic>(
      settingKey: 'player.cacheSize',
      builder: (context, raw) {
        final size = normalizeCacheSize(raw);
        return Builder(
          builder: (context) => IosRow(
            title: context.t('setting_play_cache_limit'),
            value: cacheSizeLabel(context, size),
            chevron: true,
            onTap: () => _pick(context, size),
          ),
        );
      },
    );
  }
}
