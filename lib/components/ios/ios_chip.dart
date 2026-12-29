import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../common/button.dart';
import '../common/text.dart';

/// 筛选标签（分类、平台、来源）：胶囊形，未选中为浅灰底；选中样式由主题 controls.chip 决定
/// （tinted 主色淡底 + 主色字、solid 主色实底 + 反白字、outline 主色描边 + 主色字）。
/// 全应用的横向筛选栏都用它，保证同一种外观。
class IosChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onPress;
  final VoidCallback? onLongPress;
  final IconData? icon;

  /// 标签高度，单位 pt（未缩放）。
  final double height;
  const IosChip({
    super.key,
    required this.label,
    required this.active,
    required this.onPress,
    this.onLongPress,
    this.icon,
    this.height = 32,
  });

  /// 标签的底色、前景与描边：未选中为浅灰底，选中按主题 controls.chip。其它自绘标签（如分类编辑）也用它以保持一致。
  static ({Color bg, Color fg, BorderSide side}) colorsOf(MuseloTheme theme, bool active) {
    final t = theme.tokens;
    if (!active) return (bg: t.fill, fg: t.label, side: BorderSide.none);
    return switch (theme.controls.chip) {
      MuseloChipStyle.solid => (bg: t.accentSolid, fg: t.onAccent, side: BorderSide.none),
      MuseloChipStyle.outline => (bg: MuseloColors.transparent, fg: t.accent, side: BorderSide(color: t.accent, width: 1.2)),
      MuseloChipStyle.tinted => (bg: t.accentWash, fg: t.accent, side: BorderSide.none),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (:bg, :fg, :side) = colorsOf(context.theme, active);
    return Semantics(
      button: true,
      selected: active,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.6,
        onPress: onPress,
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: MuseloMotion.of(context, MuseloMotion.control),
          curve: MuseloMotion.standardCurve,
          height: scaleSizeH(height),
          padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md + 2),
          alignment: Alignment.center,
          decoration: ShapeDecoration(color: bg, shape: StadiumBorder(side: side)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[
              Icon(icon, size: scaleSizeW(14), color: fg),
              SizedBox(width: MuseloSpace.xs),
            ],
            Flexible(
              child: MuseloText(
                label,
                size: MuseloType.ptLabel,
                fontWeight: active ? MuseloType.semibold : MuseloType.medium,
                color: fg,
                numberOfLines: 1,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
