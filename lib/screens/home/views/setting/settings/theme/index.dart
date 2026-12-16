import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../lang/i18n.dart';
import 'is_dynamic_bg.dart';
import 'is_font_shadow.dart';
import 'is_hide_bg_dark.dart';
import 'theme.dart';

class Theme extends StatelessWidget {
  const Theme({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const AppearanceMode(),
        const ThemePicker(),
        IosSection(
          header: context.t('appearance_display'),
          children: const [
            IosRowDivided(children: [IsHideBgDark(), IsDynamicBg(), IsFontShadow()]),
          ],
        ),
      ],
    );
  }
}
