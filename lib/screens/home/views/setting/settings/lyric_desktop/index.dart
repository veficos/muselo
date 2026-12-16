import 'package:flutter/widgets.dart';

import '../../../../../../lang/i18n.dart';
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

class LyricDesktop extends StatelessWidget {
  const LyricDesktop({super.key});

  @override
  Widget build(BuildContext context) {
    return Section(title: context.t('setting_lyric_desktop'), children: const [
      IsShowLyric(),
      IsLockLyric(),
      IsShowToggleAnima(),
      IsSingleLine(),
      Theme(),
      TextSize(),
      ViewWidth(),
      MaxLineNum(),
      TextOpacity(),
      TextPositionX(),
      TextPositionY(),
    ]);
  }
}
