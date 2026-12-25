import 'package:flutter/widgets.dart';

import '../../../../../../lang/i18n.dart';
import '../../../../../../utils/platform_features.dart';
import '../../components/section.dart';
import 'is_lock_lyric.dart';
import 'is_show_lyric.dart';
import 'is_show_toggle_anima.dart';
import 'is_single_line.dart';
import 'max_line_num.dart';
import 'text_opacity.dart';
import 'text_position_x.dart';
import 'text_position_y.dart';
import 'text_size.dart';
import 'theme.dart';
import 'view_width.dart';

/// 设置 › 桌面歌词（PC 浮动歌词窗 / Android 悬浮窗）。
class LyricDesktop extends StatelessWidget {
  const LyricDesktop({super.key});

  @override
  Widget build(BuildContext context) {
    // 桌面版歌词窗没有切换动画、多行折行与竖直对齐这几项（Android 悬浮窗独有），不显示
    final desktop = isDesktopPlatform;
    return Section(title: context.t('setting_lyric_desktop'), children: [
      const IsShowLyric(),
      const IsLockLyric(),
      if (!desktop) const IsShowToggleAnima(),
      const IsSingleLine(),
      const Theme(),
      const TextSize(),
      const ViewWidth(),
      if (!desktop) const MaxLineNum(),
      const TextOpacity(),
      const TextPositionX(),
      if (!desktop) const TextPositionY(),
    ]);
  }
}
