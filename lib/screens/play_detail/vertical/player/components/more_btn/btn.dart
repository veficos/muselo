import 'package:flutter/widgets.dart';

import '../../../../components/icon_btn.dart';

import '../../../../../../components/common/icon.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../theme/tokens/tokens.dart';

double get btnWidth => scaleSizeW(36);
const btnIconSize = 24.0;

class Btn extends StatelessWidget {
  final String icon;
  final Color? color;
  final VoidCallback onPress;
  final VoidCallback? onLongPress;
  const Btn({super.key, required this.icon, this.color, required this.onPress, this.onLongPress});

  /// 供 PlayDetailBtnBuilder 使用
  static Widget build_({required String icon, Color? color, required VoidCallback onPress, VoidCallback? onLongPress}) =>
      Btn(icon: icon, color: color, onPress: onPress, onLongPress: onLongPress);

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsetsDirectional.only(start: scaleSizeW(5)),
        child: PlayDetailIconHit(
          icon: icon,
          size: btnWidth,
          onPress: onPress,
          onLongPress: onLongPress,
          child: Center(child: MuseloIcon(icon, color: color ?? context.theme.tokens.labelSecondary, size: btnIconSize)),
        ),
      );
}
