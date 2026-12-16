import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../core/common.dart';
import '../../../../../../core/music/utils.dart' show TRY_QUALITYS_LIST;
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/setting/hook.dart';
import '../../components/check_box_item.dart';
import '../../components/section.dart';
import '../../components/sub_title.dart';

final _playQualityList = [...TRY_QUALITYS_LIST, '128k'].reversed.toList();

/// 音质的显示名（「无损（FLAC）」）；未知值原样显示。
String playQualityLabel(BuildContext context, String? id) {
  if (id == null || id.isEmpty) return '';
  final key = 'setting_play_quality_$id';
  final label = context.t(key);
  return label == key ? id : label;
}

/// 设置首页摘要用的短名：去掉括号里的说明（「无损（FLAC）」→「无损」）。
String playQualityShortLabel(BuildContext context, String? id) =>
    playQualityLabel(context, id).replaceAll(RegExp(r'\s*[（(].*[)）]\s*$'), '');

class PlayHighQuality extends StatelessWidget with SettingSubSection {
  const PlayHighQuality({super.key});

  @override
  Widget build(BuildContext context) {
    return SubTitle(title: context.t('setting_play_play_quality'), footer: context.t('setting_play_play_quality_tip'), children: [
      SettingValueBuilder<String?>(
        settingKey: 'player.playQuality',
        builder: (context, q) => IosRowDivided(children: [
          for (final id in _playQualityList)
            CheckBoxItem(
              key: ValueKey(id),
              check: q == id,
              label: playQualityLabel(context, id),
              onChange: (_) => updateSetting({'player.playQuality': id}),
              need: true,
            ),
        ]),
      ),
    ]);
  }
}
