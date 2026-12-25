import 'package:flutter/widgets.dart';

import '../../../../../components/common/text.dart';
import '../../../../../components/glass/glass_segmented.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../core/common.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../store/setting/hook.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';

const _alignList = ['left', 'center', 'right'];

/// 歌词对齐设置行（`playDetail.style.align`）：标题加撑满宽度的左 / 中 / 右分段控件。
class SettingLrcAlign extends StatelessWidget {
  const SettingLrcAlign({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return IosRowShell(
      padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.rowInset, scaleSizeH(11), IosMetrics.rowInset, scaleSizeH(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        MuseloText(context.t('play_detail_setting_lrc_align'), size: IosType.ptBody, color: IosColors.label(theme)),
        SizedBox(height: scaleSizeH(9)),
        SettingValueBuilder<String>(
          settingKey: 'playDetail.style.align',
          builder: (context, align) => GlassSegmented<String>(
            values: _alignList,
            selected: align,
            labelOf: (id) => context.t('play_detail_setting_lrc_align_$id'),
            expand: true,
            height: 30,
            onChanged: (id) {
              IosHaptics.selection();
              updateSetting({'playDetail.style.align': id});
            },
          ),
        ),
      ]),
    );
  }
}
