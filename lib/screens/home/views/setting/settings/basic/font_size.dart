import 'package:flutter/widgets.dart';

import '../../../../../../components/common/text.dart';
import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../core/common.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/common/hook.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../components/slider.dart';

// 可选的字号缩放档位与对应的语言键。
const _list = [
  (0.8, 'setting_basic_font_size_80'),
  (0.9, 'setting_basic_font_size_90'),
  (1.0, 'setting_basic_font_size_100'),
  (1.1, 'setting_basic_font_size_110'),
  (1.2, 'setting_basic_font_size_120'),
  (1.3, 'setting_basic_font_size_130'),
  (1.5, 'setting_basic_font_size_150'),
  (1.75, 'setting_basic_font_size_175'),
  (2.0, 'setting_basic_font_size_200'),
];

// 与当前字号最接近的档位下标（兼容不在档位上的旧值）。
int _indexOf(double size) {
  var best = 0;
  for (var i = 1; i < _list.length; i++) {
    if ((_list[i].$1 - size).abs() < (_list[best].$1 - size).abs()) best = i;
  }
  return best;
}

/// 外观 › 文字大小：预览文字 + 分档滑块，拖动时有选择触感并立即应用。
class FontSize extends StatelessWidget {
  const FontSize({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return FontSizeBuilder(builder: (context, fontSize) {
      final index = _indexOf(fontSize);
      Widget a(double size) => MuseloText('A', color: IosColors.secondaryLabel(theme), style: TextStyle(fontSize: scaleSizeW(size)));
      return IosSection(
        header: context.t('appearance_text_size'),
        footer: context.t('appearance_text_size_tip'),
        children: [
          IosRowShell(
            padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.rowInset, scaleSizeH(14), IosMetrics.rowInset, scaleSizeH(6)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: MuseloText(
                    context.t('setting_basic_font_size_preview'),
                    color: IosColors.label(theme),
                    style: TextStyle(fontSize: getTextSize(14) * fontSize),
                  ),
                ),
                SizedBox(width: scaleSizeW(8)),
                MuseloText(context.t(_list[index].$2), size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme), numberOfLines: 1),
              ]),
              SizedBox(height: scaleSizeH(8)),
              Semantics(
                label: context.t('appearance_text_size'),
                value: context.t(_list[index].$2),
                child: Row(children: [
                  a(13),
                  SizedBox(width: scaleSizeW(10)),
                  Expanded(
                    child: Slider(
                      value: index.toDouble(),
                      minimumValue: 0,
                      maximumValue: (_list.length - 1).toDouble(),
                      step: 1,
                      onValueChange: (v) {
                        final i = v.round();
                        if (i == index) return;
                        IosHaptics.selection();
                        setFontSize(_list[i].$1);
                      },
                    ),
                  ),
                  SizedBox(width: scaleSizeW(10)),
                  a(21),
                ]),
              ),
            ]),
          ),
        ],
      );
    });
  }
}
