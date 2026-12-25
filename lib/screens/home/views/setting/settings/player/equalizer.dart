import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../config/constant.dart' show ComponentIds;
import '../../../../../../core/equalizer/index.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../navigation/navigation.dart' as navigations;
import '../../../../../../store/common/state.dart';
import '../../../../../../store/setting/hook.dart';

/// 「均衡器」行：显示当前状态（关闭或所选均衡器的名称），点按进入均衡器页。均衡器列表变化时刷新。
class EqualizerRow extends StatefulWidget {
  const EqualizerRow({super.key});

  @override
  State<EqualizerRow> createState() => _EqualizerRowState();
}

class _EqualizerRowState extends State<EqualizerRow> {
  @override
  void initState() {
    super.initState();
    equalizerRegistryRevision.addListener(_changed);
    initEqualizerRegistry().then((_) => _changed());
  }

  @override
  void dispose() {
    equalizerRegistryRevision.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<bool>(
      settingKey: enableSettingKey,
      builder: (context, enabled) => SettingValueBuilder<dynamic>(
        settingKey: idSettingKey,
        builder: (context, _) => IosRow(
          title: context.t('equalizer_title'),
          value: enabled ? (selectedEqualizerScript?.name ?? '') : context.t('equalizer_off'),
          leading: const IosIconTile(CupertinoIcons.slider_horizontal_3),
          chevron: true,
          onTap: () => navigations.pushEqualizerScreen(commonState.componentIds[ComponentIds.home]),
        ),
      ),
    );
  }
}
