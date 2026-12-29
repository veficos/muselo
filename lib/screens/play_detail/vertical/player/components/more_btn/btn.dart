import 'package:flutter/widgets.dart';

import '../../../../components/icon_btn.dart';

import '../../../../../../components/common/icon.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../theme/tokens/tokens.dart';

double get btnWidth => scaleSizeW(36);
const btnIconSize = 24.0;

/// 竖屏底部功能按钮行使用的图标按钮。
class Btn extends StatelessWidget {
  final String icon;
  final Color? color;
  final VoidCallback onPress;
  final VoidCallback? onLongPress;
  const Btn({super.key, required this.icon, this.color, required this.onPress, this.onLongPress});

  /// 符合 [PlayDetailBtnBuilder] 签名的构造器，可直接传给 btn_actions 中的功能按钮。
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
