import 'package:flutter/widgets.dart';

import '../../components/icon_btn.dart';

import '../../../../config/constant.dart' as constant;
import '../../../../utils/pixel_ratio.dart';

double get headerHeight => scaleSizeH(constant.headerHeight);

/// 竖屏页头的玻璃圆形按钮。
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
  Widget build(BuildContext context) => PlayDetailGlassBtn(icon: icon, color: color, onPress: onPress, onLongPress: onLongPress);
}
